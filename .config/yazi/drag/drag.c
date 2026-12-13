/*
 * drag - drag files out of a terminal file manager into another window (browser upload boxes, chat, ...).
 *
 *   drag FILE...        small window with one draggable row per file, plus "All" for several files
 *   drag --uris FILE... print the file:// URIs it would hand to a drop target and exit (for tests)
 *
 * The window closes after a drop, on Esc or q. Colors come from ~/.config/gtk-3.0/gtk.css (matugen).
 * yazi runs it on Ctrl+n for the selected files (yazi/keymap.toml).
 *
 * Build: make -C ~/.config/yazi/drag
 */
#include <gtk/gtk.h>
#include <stdlib.h>
#include <string.h>

static const char *CSS =
    "window.drag { background-color: alpha(@window_bg_color, 0.96); border: 1px solid @borders; }"
    ".drag, .drag * { font-family: 'JetBrainsMono Nerd Font'; font-size: 13px; }"
    ".drag .head { padding: 9px 12px; border-bottom: 1px solid @borders; font-weight: bold; }"
    ".drag .hint { padding: 5px 12px; border-top: 1px solid @borders; font-size: 11px; color: @theme_unfocused_fg_color; }"
    ".drag .item { padding: 8px 12px; }"
    ".drag .item:hover { background-color: @accent_bg_color; }"
    ".drag .item:hover label { color: @accent_fg_color; }"
    ".drag .all { border-bottom: 1px solid @borders; }";

static const GtkTargetEntry TARGETS[] = {
    {"text/uri-list", 0, 0},
    {"text/plain", 0, 1},
};

typedef struct {
    char **uris;  /* NULL-terminated */
    char **paths; /* NULL-terminated, same files */
} Payload;

static void on_get(GtkWidget *w, GdkDragContext *ctx, GtkSelectionData *sel, guint info, guint time, gpointer data)
{
    (void)w; (void)ctx; (void)time;
    Payload *p = data;
    if (info == 0) {
        gtk_selection_data_set_uris(sel, p->uris);
    } else {
        char *txt = g_strjoinv("\n", p->paths);
        gtk_selection_data_set_text(sel, txt, -1);
        g_free(txt);
    }
}

static void on_end(GtkWidget *w, GdkDragContext *ctx, gpointer unused)
{
    (void)w; (void)ctx; (void)unused;
    gtk_main_quit();
}

static gboolean on_key(GtkWidget *w, GdkEventKey *e, gpointer unused)
{
    (void)w; (void)unused;
    if (e->keyval == GDK_KEY_Escape || e->keyval == GDK_KEY_q) { gtk_main_quit(); return TRUE; }
    return FALSE;
}

static GtkWidget *item(const char *text, GIcon *icon, Payload *p, gboolean all)
{
    GtkWidget *eb = gtk_event_box_new();
    GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10);
    GtkStyleContext *sc = gtk_widget_get_style_context(row);
    gtk_style_context_add_class(sc, "item");
    if (all) gtk_style_context_add_class(sc, "all");
    GtkWidget *img = icon ? gtk_image_new_from_gicon(icon, GTK_ICON_SIZE_LARGE_TOOLBAR)
                          : gtk_image_new_from_icon_name("document-multiple", GTK_ICON_SIZE_LARGE_TOOLBAR);
    gtk_box_pack_start(GTK_BOX(row), img, FALSE, FALSE, 0);
    GtkWidget *l = gtk_label_new(text);
    gtk_label_set_xalign(GTK_LABEL(l), 0);
    gtk_label_set_ellipsize(GTK_LABEL(l), PANGO_ELLIPSIZE_MIDDLE);
    gtk_label_set_max_width_chars(GTK_LABEL(l), 36);
    gtk_box_pack_start(GTK_BOX(row), l, TRUE, TRUE, 0);
    gtk_container_add(GTK_CONTAINER(eb), row);
    gtk_drag_source_set(eb, GDK_BUTTON1_MASK, TARGETS, G_N_ELEMENTS(TARGETS), GDK_ACTION_COPY);
    if (icon) gtk_drag_source_set_icon_gicon(eb, icon);
    g_signal_connect(eb, "drag-data-get", G_CALLBACK(on_get), p);
    g_signal_connect(eb, "drag-end", G_CALLBACK(on_end), NULL);
    return eb;
}

int main(int argc, char **argv)
{
    gboolean print = argc > 1 && !strcmp(argv[1], "--uris");
    int first = print ? 2 : 1;
    if (argc <= first) {
        fprintf(stderr, "usage: drag [--uris] FILE...\n");
        return 2;
    }

    int n = argc - first;
    GPtrArray *paths = g_ptr_array_new(), *uris = g_ptr_array_new();
    for (int i = 0; i < n; i++) {
        char *abs = g_canonicalize_filename(argv[first + i], NULL);
        char *uri = g_filename_to_uri(abs, NULL, NULL);
        if (!uri || !g_file_test(abs, G_FILE_TEST_EXISTS)) {
            fprintf(stderr, "drag: cannot use %s\n", argv[first + i]);
            return 1;
        }
        g_ptr_array_add(paths, abs);
        g_ptr_array_add(uris, uri);
    }
    g_ptr_array_add(paths, NULL);
    g_ptr_array_add(uris, NULL);
    if (print) {
        for (int i = 0; i < n; i++) puts(g_ptr_array_index(uris, i));
        return 0;
    }

    g_set_prgname("yazi-drag"); /* the Wayland app id, for the window rule */
    gtk_init(&argc, &argv);
    GtkCssProvider *css = gtk_css_provider_new();
    gtk_css_provider_load_from_data(css, CSS, -1, NULL);
    gtk_style_context_add_provider_for_screen(gdk_screen_get_default(), GTK_STYLE_PROVIDER(css),
                                              GTK_STYLE_PROVIDER_PRIORITY_USER + 1);

    GtkWidget *win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(win), "Drag");
    gtk_window_set_decorated(GTK_WINDOW(win), FALSE);
    gtk_window_set_default_size(GTK_WINDOW(win), 380, -1);
    gtk_style_context_add_class(gtk_widget_get_style_context(win), "drag");
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_style_context_add_class(gtk_widget_get_style_context(box), "drag");
    gtk_container_add(GTK_CONTAINER(win), box);

    GtkWidget *head = gtk_label_new(n == 1 ? "Drag file" : "Drag files");
    gtk_label_set_xalign(GTK_LABEL(head), 0);
    gtk_style_context_add_class(gtk_widget_get_style_context(head), "head");
    gtk_box_pack_start(GTK_BOX(box), head, FALSE, FALSE, 0);

    if (n > 1) {
        Payload *all = g_new0(Payload, 1);
        all->uris = (char **)uris->pdata;
        all->paths = (char **)paths->pdata;
        char *t = g_strdup_printf("All %d files", n);
        gtk_box_pack_start(GTK_BOX(box), item(t, NULL, all, TRUE), FALSE, FALSE, 0);
        g_free(t);
    }
    for (int i = 0; i < n; i++) {
        Payload *p = g_new0(Payload, 1);
        p->uris = g_new0(char *, 2);
        p->paths = g_new0(char *, 2);
        p->uris[0] = g_ptr_array_index(uris, i);
        p->paths[0] = g_ptr_array_index(paths, i);
        GFile *f = g_file_new_for_path(p->paths[0]);
        GFileInfo *info = g_file_query_info(f, "standard::icon", G_FILE_QUERY_INFO_NONE, NULL, NULL);
        GIcon *icon = info ? g_file_info_get_icon(info) : NULL;
        char *base = g_path_get_basename(p->paths[0]);
        gtk_box_pack_start(GTK_BOX(box), item(base, icon, p, FALSE), FALSE, FALSE, 0);
        g_free(base);
    }

    GtkWidget *hint = gtk_label_new("drag a row into a window  ·  Esc closes");
    gtk_label_set_xalign(GTK_LABEL(hint), 0);
    gtk_style_context_add_class(gtk_widget_get_style_context(hint), "hint");
    gtk_box_pack_end(GTK_BOX(box), hint, FALSE, FALSE, 0);

    g_signal_connect(win, "key-press-event", G_CALLBACK(on_key), NULL);
    g_signal_connect(win, "destroy", G_CALLBACK(gtk_main_quit), NULL);
    gtk_widget_show_all(win);
    gtk_main();
    return 0;
}
