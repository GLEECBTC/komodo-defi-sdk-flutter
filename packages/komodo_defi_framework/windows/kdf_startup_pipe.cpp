// Windows startup transport for the bundled KDF executable.
#include <winsock2.h>
#include <windows.h>
#include <iphlpapi.h>

#include <array>
#include <cstddef>
#include <memory>
#include <new>
#include <utility>
#include <vector>

namespace {

struct CloseWinHandle {
  void operator()(HANDLE handle) const {
    if (handle != INVALID_HANDLE_VALUE) {
      CloseHandle(handle);
    }
  }
};
using WinHandle = std::unique_ptr<void, CloseWinHandle>;

constexpr std::size_t kPipeInstances = 8;
using StartupPipes = std::array<WinHandle, kPipeInstances>;

struct ChildJob {
  WinHandle process;
  WinHandle job;
};

std::unique_ptr<StartupPipes> MakeStartupPipes(const wchar_t* name,
                                               DWORD size) {
  HANDLE raw_token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &raw_token)) {
    return nullptr;
  }
  WinHandle token(raw_token);

  DWORD token_size = 0;
  GetTokenInformation(token.get(), TokenUser, nullptr, 0, &token_size);
  if (token_size == 0) {
    return nullptr;
  }
  std::vector<std::byte> token_data(token_size);
  if (!GetTokenInformation(token.get(), TokenUser, token_data.data(),
                           token_size, &token_size)) {
    return nullptr;
  }

  const auto* user = reinterpret_cast<const TOKEN_USER*>(token_data.data());
  const auto acl_size = static_cast<DWORD>(
      sizeof(ACL) + offsetof(ACCESS_ALLOWED_ACE, SidStart) +
      GetLengthSid(user->User.Sid));
  std::vector<std::byte> acl_data(acl_size);
  auto* acl = reinterpret_cast<ACL*>(acl_data.data());
  SECURITY_DESCRIPTOR descriptor{};
  if (!InitializeAcl(acl, acl_size, ACL_REVISION) ||
      !AddAccessAllowedAce(acl, ACL_REVISION, GENERIC_ALL, user->User.Sid) ||
      !InitializeSecurityDescriptor(&descriptor, SECURITY_DESCRIPTOR_REVISION) ||
      !SetSecurityDescriptorDacl(&descriptor, TRUE, acl, FALSE)) {
    return nullptr;
  }
  SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), &descriptor, FALSE};

  auto pipes = std::make_unique<StartupPipes>();
  for (std::size_t index = 0; index < pipes->size(); ++index) {
    const DWORD access = PIPE_ACCESS_OUTBOUND |
                         (index == 0 ? FILE_FLAG_FIRST_PIPE_INSTANCE : 0);
    HANDLE pipe = CreateNamedPipeW(
        name, access, PIPE_TYPE_BYTE | PIPE_NOWAIT | PIPE_REJECT_REMOTE_CLIENTS,
        static_cast<DWORD>(pipes->size()), size, 0, 0, &security);
    if (pipe == INVALID_HANDLE_VALUE) {
      return nullptr;
    }
    (*pipes)[index].reset(pipe);
  }
  return pipes;
}

}  // namespace

extern "C" __declspec(dllexport) StartupPipes* GleecKdfOpenStartupPipes(
    const wchar_t* name, DWORD size) noexcept {
  try {
    return MakeStartupPipes(name, size).release();
  } catch (...) {
    return nullptr;
  }
}

extern "C" __declspec(dllexport) ChildJob* GleecKdfTrackChild(DWORD pid) noexcept {
  WinHandle process(OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE |
                                    PROCESS_QUERY_LIMITED_INFORMATION |
                                    SYNCHRONIZE,
                                FALSE, pid));
  WinHandle job(CreateJobObjectW(nullptr, nullptr));
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  if (!process || !job ||
      !SetInformationJobObject(job.get(), JobObjectExtendedLimitInformation,
                               &limits, sizeof(limits)) ||
      !AssignProcessToJobObject(job.get(), process.get())) {
    return nullptr;
  }
  return new (std::nothrow) ChildJob{std::move(process), std::move(job)};
}

extern "C" __declspec(dllexport) DWORD GleecKdfServeStartupPipes(
    StartupPipes* pipes, const ChildJob* child, const BYTE* data,
    DWORD size) noexcept {
  if (WaitForSingleObject(child->process.get(), 0) != WAIT_TIMEOUT) {
    return ERROR_PROCESS_ABORTED;
  }
  const DWORD child_pid = GetProcessId(child->process.get());
  for (auto& pipe : *pipes) {
    if (!pipe) {
      continue;
    }
    if (ConnectNamedPipe(pipe.get(), nullptr)) {
      continue;
    }
    const DWORD error = GetLastError();
    if (error == ERROR_PIPE_LISTENING) {
      continue;
    }
    if (error == ERROR_NO_DATA) {
      // The pinned CLI opens the path for metadata before reading it.
      pipe.reset();
      continue;
    }
    if (error != ERROR_PIPE_CONNECTED) {
      return error;
    }
    ULONG client_pid = 0;
    if (!GetNamedPipeClientProcessId(pipe.get(), &client_pid)) {
      pipe.reset();
      continue;
    }
    if (client_pid != child_pid) {
      return ERROR_ACCESS_DENIED;
    }
    DWORD written = 0;
    if (!WriteFile(pipe.get(), data, size, &written, nullptr)) {
      const DWORD write_error = GetLastError();
      pipe.reset();
      if (write_error != ERROR_NO_DATA && write_error != ERROR_BROKEN_PIPE &&
          write_error != ERROR_PIPE_NOT_CONNECTED) {
        return write_error;
      }
      continue;
    }
    pipe.reset();  // Close the writing end so the CLI's read-to-EOF returns.
    if (written != size) {
      return ERROR_WRITE_FAULT;
    }
  }
  return ERROR_SUCCESS;
}

extern "C" __declspec(dllexport) BOOL GleecKdfOwnsRpcListener(
    const ChildJob* child, USHORT port) noexcept {
  try {
    if (WaitForSingleObject(child->process.get(), 0) != WAIT_TIMEOUT) {
      return FALSE;
    }
    DWORD size = 0;
    if (GetExtendedTcpTable(nullptr, &size, FALSE, AF_INET,
                            TCP_TABLE_OWNER_PID_LISTENER, 0) !=
        ERROR_INSUFFICIENT_BUFFER) {
      return FALSE;
    }
    std::vector<std::byte> buffer(size);
    if (GetExtendedTcpTable(buffer.data(), &size, FALSE, AF_INET,
                            TCP_TABLE_OWNER_PID_LISTENER, 0) != NO_ERROR) {
      return FALSE;
    }
    const DWORD pid = GetProcessId(child->process.get());
    const auto* table =
        reinterpret_cast<const MIB_TCPTABLE_OWNER_PID*>(buffer.data());
    for (DWORD i = 0; i < table->dwNumEntries; ++i) {
      const auto& row = table->table[i];
      if (row.dwOwningPid == pid && row.dwLocalPort == htons(port) &&
          row.dwLocalAddr == htonl(INADDR_LOOPBACK)) {
        return TRUE;
      }
    }
    return FALSE;
  } catch (...) {
    return FALSE;
  }
}

extern "C" __declspec(dllexport) void GleecKdfCloseStartupPipes(
    StartupPipes* pipes) noexcept {
  delete pipes;
}

extern "C" __declspec(dllexport) void GleecKdfReleaseChild(
    ChildJob* child) noexcept {
  delete child;
}
