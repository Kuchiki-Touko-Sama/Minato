package server

import (
	"context"
	"encoding/json"
	"log"
	"net"
	"os"
	"strconv"
	"strings"

	"rk-xferd/internal/protocol"
)

const (
	// DefaultDiscoverAddr is the UDP LAN discovery responder port.
	DefaultDiscoverAddr = ":9002"
	discoverMagic       = "RK_DISCOVER_V1"
)

func (s *Server) serveDiscovery(ctx context.Context) {
	addr := s.cfg.DiscoverAddr
	if addr == "" || addr == "off" {
		return
	}
	pc, err := net.ListenPacket("udp4", addr)
	if err != nil {
		// Discovery is best-effort; never block TCP :9000/:9001 startup.
		log.Printf("UDP 自动发现监听 %s 失败（已忽略，仍可通过 TCP 扫描发现）: %v", addr, err)
		return
	}
	defer pc.Close()

	go func() {
		<-ctx.Done()
		_ = pc.Close()
	}()

	ctrlPort := parseBoundPort(s.ctrlLn.Addr(), 9000)
	dataPort := parseBoundPort(s.dataLn.Addr(), 9001)
	ctrlHost := parseBoundHost(s.ctrlLn.Addr())
	host, _ := os.Hostname()
	if s.cfg.Sim && host == "" {
		host = "elf2-rk3588-sim"
	}

	replyMap := map[string]any{
		"service":       "rk-xferd",
		"proto_ver":     protocol.ProtoVersion,
		"agent_ver":     protocol.AgentVersion,
		"hostname":      host,
		"arch":          reportedArch(s.cfg.Sim),
		"ctrl_port":     ctrlPort,
		"data_port":     dataPort,
		"sim":           s.cfg.Sim,
		"auth_required": s.cfg.Token != "",
	}
	if ctrlHost != "" {
		replyMap["ctrl_host"] = ctrlHost
	}
	reply, _ := json.Marshal(replyMap)

	buf := make([]byte, 512)
	for {
		n, remoteAddr, err := pc.ReadFrom(buf)
		if err != nil {
			if ctx.Err() != nil {
				return
			}
			continue
		}
		if strings.TrimSpace(string(buf[:n])) == discoverMagic {
			_, _ = pc.WriteTo(reply, remoteAddr)
		}
	}
}

func parseBoundPort(addr net.Addr, fallback int) int {
	if addr == nil {
		return fallback
	}
	_, portStr, err := net.SplitHostPort(addr.String())
	if err != nil {
		return fallback
	}
	p, err := strconv.Atoi(portStr)
	if err != nil || p <= 0 {
		return fallback
	}
	return p
}

// parseBoundHost returns the explicit host IP when bound to a specific non-wildcard
// address (e.g. "127.0.0.1"), or "" when listening on all interfaces ("0.0.0.0" / "::").
func parseBoundHost(addr net.Addr) string {
	if addr == nil {
		return ""
	}
	host, _, err := net.SplitHostPort(addr.String())
	if err != nil {
		return ""
	}
	ip := net.ParseIP(host)
	if ip == nil || ip.IsUnspecified() {
		return ""
	}
	return host
}
