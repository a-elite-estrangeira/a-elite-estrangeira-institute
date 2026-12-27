#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    pub(crate) fn IsDebuggerPresent() -> i32;
    pub(crate) fn CheckRemoteDebuggerPresent(process: *mut std::ffi::c_void, present: *mut i32) -> i32;
    pub(crate) fn GetCurrentProcess() -> *mut std::ffi::c_void;
    pub(crate) fn CreateToolhelp32Snapshot(flags: u32, process_id: u32) -> *mut std::ffi::c_void;
    pub(crate) fn Module32FirstW(snapshot: *mut std::ffi::c_void, entry: *mut ModuleEntry32W) -> i32;
    pub(crate) fn Module32NextW(snapshot: *mut std::ffi::c_void, entry: *mut ModuleEntry32W) -> i32;
    pub(crate) fn Thread32First(snapshot: *mut std::ffi::c_void, entry: *mut ThreadEntry32) -> i32;
    pub(crate) fn Thread32Next(snapshot: *mut std::ffi::c_void, entry: *mut ThreadEntry32) -> i32;
    pub(crate) fn OpenThread(desired_access: u32, inherit_handle: i32, thread_id: u32) -> *mut std::ffi::c_void;
    pub(crate) fn CloseHandle(handle: *mut std::ffi::c_void) -> i32;
    pub(crate) fn GetCurrentProcessId() -> u32;
    pub(crate) fn GetWindowsDirectoryW(buffer: *mut u16, size: u32) -> u32;
    pub(crate) fn GetModuleFileNameW(module: *mut std::ffi::c_void, buffer: *mut u16, size: u32) -> u32;
    pub(crate) fn GetModuleHandleW(module_name: *const u16) -> *mut std::ffi::c_void;
    pub(crate) fn GetEnvironmentVariableW(name: *const u16, buffer: *mut u16, size: u32) -> u32;
    pub(crate) fn VirtualQuery(
        address: *const std::ffi::c_void,
        buffer: *mut MemoryBasicInformation,
        length: usize,
    ) -> usize;
    pub(crate) fn GetSystemFirmwareTable(
        provider_signature: u32,
        table_id: u32,
        buffer: *mut std::ffi::c_void,
        buffer_size: u32,
    ) -> u32;
    pub(crate) fn CreateFileW(
        file_name: *const u16,
        desired_access: u32,
        share_mode: u32,
        security_attributes: *mut std::ffi::c_void,
        creation_disposition: u32,
        flags_and_attributes: u32,
        template_file: *mut std::ffi::c_void,
    ) -> *mut std::ffi::c_void;
    pub(crate) fn DeviceIoControl(
        handle: *mut std::ffi::c_void,
        control_code: u32,
        in_buffer: *const std::ffi::c_void,
        in_buffer_size: u32,
        out_buffer: *mut std::ffi::c_void,
        out_buffer_size: u32,
        bytes_returned: *mut u32,
        overlapped: *mut std::ffi::c_void,
    ) -> i32;
    pub(crate) fn GetShortPathNameW(
        long_path: *const u16,
        short_path: *mut u16,
        buffer_size: u32,
    ) -> u32;
}

#[cfg(windows)]
#[link(name = "ntdll")]
unsafe extern "system" {
    pub(crate) fn NtQueryInformationThread(
        thread_handle: *mut std::ffi::c_void,
        thread_information_class: u32,
        thread_information: *mut std::ffi::c_void,
        thread_information_length: u32,
        return_length: *mut u32,
    ) -> i32;
    pub(crate) fn NtQueryInformationProcess(
        process_handle: *mut std::ffi::c_void,
        process_information_class: u32,
        process_information: *mut std::ffi::c_void,
        process_information_length: u32,
        return_length: *mut u32,
    ) -> i32;
    pub(crate) fn NtQuerySystemInformation(
        system_information_class: u32,
        system_information: *mut std::ffi::c_void,
        system_information_length: u32,
        return_length: *mut u32,
    ) -> i32;
}

#[cfg(windows)]
#[link(name = "bcrypt")]
unsafe extern "system" {
    pub(crate) fn BCryptGenRandom(
        h_algorithm: *mut std::ffi::c_void,
        pb_buffer: *mut u8,
        cb_buffer: u32,
        dw_flags: u32,
    ) -> i32;
    pub(crate) fn BCryptOpenAlgorithmProvider(
        alg_handle: *mut *mut std::ffi::c_void,
        alg_id: *const u16,
        implementation: *const u16,
        flags: u32,
    ) -> i32;
    pub(crate) fn BCryptCreateHash(
        alg_handle: *mut std::ffi::c_void,
        hash_handle: *mut *mut std::ffi::c_void,
        hash_object: *mut u8,
        hash_object_size: u32,
        secret: *mut u8,
        secret_size: u32,
        flags: u32,
    ) -> i32;
    pub(crate) fn BCryptHashData(
        hash_handle: *mut std::ffi::c_void,
        input: *mut u8,
        input_size: u32,
        flags: u32,
    ) -> i32;
    pub(crate) fn BCryptFinishHash(
        hash_handle: *mut std::ffi::c_void,
        output: *mut u8,
        output_size: u32,
        flags: u32,
    ) -> i32;
    pub(crate) fn BCryptDestroyHash(hash_handle: *mut std::ffi::c_void) -> i32;
    pub(crate) fn BCryptCloseAlgorithmProvider(alg_handle: *mut std::ffi::c_void, flags: u32) -> i32;
}

#[cfg(windows)]
#[link(name = "iphlpapi")]
unsafe extern "system" {
    pub(crate) fn GetExtendedTcpTable(
        tcp_table: *mut std::ffi::c_void,
        size: *mut u32,
        sort: i32,
        ip_version: u32,
        table_class: u32,
        reserved: u32,
    ) -> u32;
    pub(crate) fn GetAdaptersAddresses(
        family: u32,
        flags: u32,
        reserved: *mut std::ffi::c_void,
        adapter_addresses: *mut std::ffi::c_void,
        size_pointer: *mut u32,
    ) -> u32;
}

#[cfg(windows)]
#[link(name = "advapi32")]
unsafe extern "system" {
    pub(crate) fn OpenProcessToken(
        process_handle: *mut std::ffi::c_void,
        desired_access: u32,
        token_handle: *mut *mut std::ffi::c_void,
    ) -> i32;
    pub(crate) fn LookupPrivilegeValueA(
        system_name: *const u8,
        name: *const u8,
        luid: *mut Luid,
    ) -> i32;
    pub(crate) fn AdjustTokenPrivileges(
        token_handle: *mut std::ffi::c_void,
        disable_all: i32,
        new_state: *const TokenPrivileges,
        buffer_length: u32,
        previous_state: *mut TokenPrivileges,
        return_length: *mut u32,
    ) -> i32;
    pub(crate) fn RegOpenKeyExW(
        hkey: *mut std::ffi::c_void,
        sub_key: *const u16,
        options: u32,
        sam_desired: u32,
        result: *mut *mut std::ffi::c_void,
    ) -> i32;
    pub(crate) fn RegCloseKey(hkey: *mut std::ffi::c_void) -> i32;
    pub(crate) fn RegQueryValueExW(
        hkey: *mut std::ffi::c_void,
        value_name: *const u16,
        reserved: *mut u32,
        value_type: *mut u32,
        data: *mut u8,
        data_size: *mut u32,
    ) -> i32;
    pub(crate) fn RegCreateKeyExW(
        hkey: *mut std::ffi::c_void,
        sub_key: *const u16,
        reserved: u32,
        class: *mut u16,
        options: u32,
        sam_desired: u32,
        security_attributes: *mut std::ffi::c_void,
        result: *mut *mut std::ffi::c_void,
        disposition: *mut u32,
    ) -> i32;
    pub(crate) fn RegSetValueExW(
        hkey: *mut std::ffi::c_void,
        value_name: *const u16,
        reserved: u32,
        value_type: u32,
        data: *const u8,
        data_size: u32,
    ) -> i32;
    pub(crate) fn RegDeleteValueW(hkey: *mut std::ffi::c_void, value_name: *const u16) -> i32;
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct ModuleEntry32W {
    pub(crate) dw_size: u32,
    pub(crate) th32_module_id: u32,
    pub(crate) th32_process_id: u32,
    pub(crate) glblcnt_usage: u32,
    pub(crate) proccnt_usage: u32,
    pub(crate) mod_base_addr: *mut u8,
    pub(crate) mod_base_size: u32,
    pub(crate) h_module: *mut std::ffi::c_void,
    pub(crate) sz_module: [u16; 256],
    pub(crate) sz_exe_path: [u16; 260],
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct ThreadEntry32 {
    pub(crate) dw_size: u32,
    pub(crate) cnt_usage: u32,
    pub(crate) th32_thread_id: u32,
    pub(crate) th32_owner_process_id: u32,
    pub(crate) tp_base_pri: i32,
    pub(crate) tp_delta_pri: i32,
    pub(crate) dw_flags: u32,
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct Luid {
    pub(crate) low_part: u32,
    pub(crate) high_part: i32,
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct LuidAndAttributes {
    pub(crate) luid: Luid,
    pub(crate) attributes: u32,
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct TokenPrivileges {
    pub(crate) privilege_count: u32,
    pub(crate) privileges: [LuidAndAttributes; 1],
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct MemoryBasicInformation {
    pub(crate) base_address: *mut std::ffi::c_void,
    pub(crate) allocation_base: *mut std::ffi::c_void,
    pub(crate) allocation_protect: u32,
    pub(crate) partition_id: u16,
    pub(crate) region_size: usize,
    pub(crate) state: u32,
    pub(crate) protect: u32,
    pub(crate) mem_type: u32,
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct TcpRowOwnerPid {
    pub(crate) state: u32,
    pub(crate) local_addr: u32,
    pub(crate) local_port: u32,
    pub(crate) remote_addr: u32,
    pub(crate) remote_port: u32,
    pub(crate) owning_pid: u32,
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct TcpTableOwnerPid {
    pub(crate) num_entries: u32,
    pub(crate) table: [TcpRowOwnerPid; 0],
}

#[cfg(windows)]
#[repr(C)]
pub(crate) struct StoragePropertyQuery {
    pub(crate) property_id: u32,
    pub(crate) query_type: u32,
    pub(crate) additional_parameters: [u8; 1],
}
