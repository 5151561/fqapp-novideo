#include <unistd.h>

#include "my_application.h"

int main(int argc, char** argv) {
  g_autoptr(MyApplication) app = my_application_new();
  const int status = g_application_run(G_APPLICATION(app), argc, argv);
  // Flutter 3.50 disposes the GTK view and Mesa's GL driver while the raster
  // thread is still running, so both the old GTK close path and the process
  // exit handlers crash on X11 (flutter/flutter#196679, #189379). Dart has
  // already flushed storage before requesting exit, so skip the exit handlers.
  _exit(status);
}
