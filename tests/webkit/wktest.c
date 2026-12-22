/* Minimal WebKitGTK 2.54 (webkit2gtk-4.1) case for the WebKitWebProcess
 * teardown abort (SIGABRT in WTF::RunLoop::TimerBase's destructor).
 * Loads a local page that animates a canvas and a WebGL context, waits a
 * moment, then closes the window and returns from main, so the process is
 * torn down like an application that quits.
 *
 * Usage: wktest [uri] [milliseconds-before-quit]
 */
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <stdlib.h>

static gboolean quit_now(gpointer loop)
{
    g_main_loop_quit((GMainLoop *)loop);
    return G_SOURCE_REMOVE;
}

static void load_changed(WebKitWebView *view, WebKitLoadEvent event, gpointer loop)
{
    if (event != WEBKIT_LOAD_FINISHED)
        return;
    g_print("wktest: load finished, animating for %s ms\n", (const char *)g_object_get_data(G_OBJECT(view), "delay"));
    g_timeout_add(atoi((const char *)g_object_get_data(G_OBJECT(view), "delay")), quit_now, loop);
}

int main(int argc, char **argv)
{
    gtk_init(&argc, &argv);
    const char *uri = argc > 1 ? argv[1] : "file:///tmp/wk/page.html";
    char *delay = g_strdup(argc > 2 ? argv[2] : "1500");

    GtkWidget *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_default_size(GTK_WINDOW(window), 900, 600);
    WebKitWebView *view = WEBKIT_WEB_VIEW(webkit_web_view_new());
    g_object_set_data_full(G_OBJECT(view), "delay", delay, g_free);
    gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
    gtk_widget_show_all(window);

    GMainLoop *loop = g_main_loop_new(NULL, FALSE);
    g_signal_connect(view, "load-changed", G_CALLBACK(load_changed), loop);
    webkit_web_view_load_uri(view, uri);
    g_main_loop_run(loop);

    g_print("wktest: closing the window and exiting\n");
    gtk_widget_destroy(window);
    while (gtk_events_pending())
        gtk_main_iteration();
    return 0;
}
