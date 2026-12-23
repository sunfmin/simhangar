// What the pool asks of processes that MoonBit's core does not answer:
// this process's id and its parent's, whether a process still runs, and
// starting `simhangar reap` detached, in a session of its own, so the end
// of the script that released a simulator does not end it. Windows, which
// has no simulators, builds with stand-ins: there this process holds what
// it leases (no parent is asked), and no reap is started detached
// (`simhangar_reap_detached` answers -1, as when one could not be).
#include <stdint.h>

#ifdef _WIN32
#include <process.h>
#include <windows.h>

int32_t simhangar_pid(void) { return (int32_t)_getpid(); }

int32_t simhangar_parent(void) { return (int32_t)_getpid(); }

// 1 when `pid` runs, else 0.
int32_t simhangar_alive(int32_t pid) {
  if (pid <= 0) return 0;
  HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
  if (h == NULL) return GetLastError() == ERROR_ACCESS_DENIED ? 1 : 0;
  DWORD code = 0;
  int32_t running = GetExitCodeProcess(h, &code) && code == STILL_ACTIVE;
  CloseHandle(h);
  return running;
}

int32_t simhangar_reap_detached(int32_t seconds) {
  (void)seconds;
  return -1;
}

#else
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

int32_t simhangar_pid(void) { return (int32_t)getpid(); }

int32_t simhangar_parent(void) { return (int32_t)getppid(); }

// 1 when `pid` runs (one of another user's too), else 0.
int32_t simhangar_alive(int32_t pid) {
  if (pid <= 0) return 0;
  if (kill((pid_t)pid, 0) == 0) return 1;
  return errno == EPERM ? 1 : 0;
}

// Starts `<this binary> reap --after <seconds>` in a session of its own,
// its stdio /dev/null and its working directory `/`, so it holds no
// directory of its caller's while it waits: 0 once started, -1 when it
// could not be. What it reads of the environment must name no path relative
// to the caller's directory (`reap_detached` in file.mbt sees to it).
int32_t simhangar_reap_detached(int32_t seconds) {
  char path[4096];
#ifdef __APPLE__
  uint32_t size = sizeof(path);
  if (_NSGetExecutablePath(path, &size) != 0) return -1;
#else
  ssize_t n = readlink("/proc/self/exe", path, sizeof(path) - 1);
  if (n < 0) return -1;
  path[n] = 0;
#endif
  char after[32];
  snprintf(after, sizeof(after), "%d", (int)seconds);
  pid_t child = fork();
  if (child < 0) return -1;
  if (child > 0) {
    waitpid(child, NULL, 0);
    return 0;
  }
  setsid();
  if (fork() != 0) _exit(0);
  int null = open("/dev/null", O_RDWR);
  if (null >= 0) {
    dup2(null, 0);
    dup2(null, 1);
    dup2(null, 2);
    if (null > 2) close(null);
  }
  if (chdir("/") != 0) _exit(127);
  char *argv[] = {path, "reap", "--after", after, NULL};
  execv(path, argv);
  _exit(127);
}
#endif
