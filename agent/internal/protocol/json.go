package protocol

import "encoding/json"

const (
	ProtoVersion = "1.0"
	AgentVersion = "0.1.0"

	DefaultChunkSize = 256 * 1024 // 256 KB
	MaxChunkSize     = 512 * 1024 // 512 KB
)

// Error codes defined in PRD 5.1.
const (
	CodeOK            = "OK"
	CodeAuth          = "ERR_AUTH"
	CodePathForbidden = "ERR_PATH_FORBIDDEN"
	CodeNotFound      = "ERR_NOT_FOUND"
	CodePermission    = "ERR_PERMISSION"
	CodeDiskFull      = "ERR_DISK_FULL"
	CodeElfMismatch   = "ERR_ELF_MISMATCH"
	CodeHashMismatch  = "ERR_HASH_MISMATCH"
	CodeProcProtected = "ERR_PROC_PROTECTED"
	CodeKmodBusy      = "ERR_KMOD_BUSY"
	CodeBusy          = "ERR_BUSY"
	CodeInternal      = "ERR_INTERNAL"
)

// Request is an NDJSON request envelope from PC -> board.
type Request struct {
	ID      uint64          `json:"id"`
	Type    string          `json:"type"`
	Cmd     string          `json:"cmd"`
	Payload json.RawMessage `json:"payload,omitempty"`
}

// Response is an NDJSON response envelope from board -> PC.
type Response struct {
	ID      uint64 `json:"id"`
	Type    string `json:"type"`
	OK      bool   `json:"ok"`
	Code    string `json:"code"`
	Msg     string `json:"msg"`
	Payload any    `json:"payload,omitempty"`
}

// Event is an unsolicited server event from board -> PC.
type Event struct {
	ID      uint64 `json:"id"`
	Type    string `json:"type"`
	Event   string `json:"event"`
	Payload any    `json:"payload,omitempty"`
}

// NewOK builds a success response.
func NewOK(id uint64, payload any) Response {
	return Response{
		ID:      id,
		Type:    "res",
		OK:      true,
		Code:    CodeOK,
		Msg:     "",
		Payload: payload,
	}
}

// NewErr builds a structured error response with a Chinese readable message.
func NewErr(id uint64, code, msg string) Response {
	return Response{
		ID:   id,
		Type: "res",
		OK:   false,
		Code: code,
		Msg:  msg,
	}
}

// NewEvent builds a server push event envelope.
func NewEvent(name string, payload any) Event {
	return Event{
		ID:      0,
		Type:    "evt",
		Event:   name,
		Payload: payload,
	}
}
