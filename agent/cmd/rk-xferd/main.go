package main

import (
	"context"
	"flag"
	"log"
	"os"
	"os/signal"
	"syscall"

	"rk-xferd/internal/server"
)

func main() {
	var cfg server.Config
	flag.StringVar(&cfg.CtrlAddr, "ctrl", ":9000", "控制通道监听地址")
	flag.StringVar(&cfg.DataAddr, "data", ":9001", "数据通道监听地址")
	flag.StringVar(&cfg.DiscoverAddr, "discover", ":9002", "局域网 UDP 自动发现监听地址（设为 off 禁用）")
	flag.StringVar(&cfg.Root, "root", "/", "允许访问的根目录边界（模拟模式建议设为沙箱目录）")
	flag.StringVar(&cfg.Workdir, "workdir", "/userdata", "PC 右栏默认打开的起始目录")
	flag.BoolVar(&cfg.Sim, "sim", false, "模拟模式开关：拦截 insmod/rmmod/dmesg/真实杀系统进程并返回 [SIM] 数据")
	flag.StringVar(&cfg.Token, "token", "", "可选的局域网连接口令")
	flag.IntVar(&cfg.TelemetryMs, "telemetry-ms", 1500, "仪表盘指标推送间隔（毫秒）")
	flag.Parse()

	srv, err := server.New(cfg)
	if err != nil {
		log.Fatalf("初始化 rk-xferd 失败: %v", err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	sigCh := make(chan os.Signal, 2)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	go func() {
		sig := <-sigCh
		log.Printf("收到信号 %v，正在停止 rk-xferd...", sig)
		cancel()
	}()

	if err := srv.Start(ctx); err != nil {
		log.Fatalf("rk-xferd 异常退出: %v", err)
	}
}
