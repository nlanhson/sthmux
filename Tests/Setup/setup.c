#include "setup.h"
#include <limits.h>
#include <removefile.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static char shell[PATH_MAX];

static void cleanUp(void) { removefile(shell, NULL, REMOVEFILE_RECURSIVE); }

static void put(const char *path, const char *text) {
  FILE *file = fopen(path, "w");
  if (!file || fputs(text, file) < 0 || fclose(file) != 0) abort();
}

__attribute__((constructor)) void setup(void) {
  if (shell[0]) return;
  char path[PATH_MAX];
  const char *temp = getenv("TMPDIR");
  if (!temp || !temp[0]) temp = "/tmp";
  const char *slash = temp[strlen(temp) - 1] == '/' ? "" : "/";
  snprintf(shell, sizeof shell, "%s%ssthmux-shell-%d", temp, slash, getpid());
  if (mkdir(shell, 0700) != 0) abort();
  atexit(cleanUp);
  setenv("ZDOTDIR", shell, 1);
  snprintf(path, sizeof path, "%s/.zshrc", shell);
  put(path, "unset HISTFILE\nPS1='❯ '\n");
  snprintf(path, sizeof path, "%s/sthmux-test-config", shell);
  put(path, "keybind = cmd+j=goto_split:left\nkeybind = cmd+l=goto_split:right\nkeybind = cmd+i=goto_split:up\nkeybind = cmd+k=goto_split:down\n");
  setenv("STHMUX_CONFIG", path, 1);
  snprintf(path, sizeof path, "%s", __FILE__);
  for (int i = 0; i < 3; i++) {
    char *end = strrchr(path, '/');
    if (!end) abort();
    *end = 0;
  }
  strlcat(path, "/Vendor/share/ghostty", sizeof path);
  setenv("GHOSTTY_RESOURCES_DIR", path, 1);
}
