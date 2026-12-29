//go:build !linux

package kmod

func listModulesOS() ([]ModuleInfo, error) {
	return nil, ErrPermission
}

func loadModuleOS(realPath string, params []string, dmesgLines int) (OpResult, error) {
	return OpResult{
		OK:        false,
		Output:    "当前非 Linux 平台且未开启 --sim，不支持 insmod",
		DmesgTail: []string{"非 Linux 平台不支持内核 dmesg 读取（请使用 --sim 模式联调）"},
	}, ErrPermission
}

func unloadModuleOS(name string, dmesgLines int) (OpResult, error) {
	return OpResult{
		OK:        false,
		Output:    "当前非 Linux 平台且未开启 --sim，不支持 rmmod",
		DmesgTail: []string{"非 Linux 平台不支持内核 dmesg 读取（请使用 --sim 模式联调）"},
	}, ErrPermission
}

func dmesgTailOS(n int) ([]string, error) {
	return []string{"非 Linux 平台不支持内核 dmesg 读取（请使用 --sim 模式联调）"}, nil
}
