// What the pool asks of processes that MoonBit's core does not answer:
// this process's id and its parent's, whether a process still runs, and
// starting `simhangar reap` detached, in a session of its own, so the end
// of the script that released a simulator does not end it.
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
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
// its stdio /dev/null: 0 once started, -1 when it could not be.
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
  char *argv[] = {path, "reap", "--after", after, NULL};
  execv(path, argv);
  _exit(127);
}
