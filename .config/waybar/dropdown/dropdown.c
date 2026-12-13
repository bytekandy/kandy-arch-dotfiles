/*
 * dropdown - small panels that hang off the waybar: notification history, removable drives, the power
 * menu and the clipboard history.
 *
 *   dropdown notif | disks | power | clip
 *
 * The panel sits under the bar, centred on the spot that was clicked (top right when started from a
 * key bind). Click outside, Esc or q closes it; starting the same panel again toggles it off.
 * Keys: j l Tab next, k h Shift+Tab previous, Enter activates. notif: c clear history, d toggle
 * do-not-disturb. disks: Enter mounts or unmounts, e ejects the whole drive.
 * clip: centred and bigger. Enter copies, / searches, s stars (starred entries stay on top and survive a
 * wipe), x deletes, w w wipes the history. Needs cliphist and wl-copy; history is recorded by
 * `wl-paste --watch cliphist store` (hypr/lua/start.lua). Favorites live in
 * $XDG_STATE_HOME/clipboard/favorites as "mime<TAB>base64" lines, thumbnails in $XDG_CACHE_HOME/clipboard-thumbs.
 * Colors come from ~/.config/gtk-3.0/gtk.css (written by matugen/desktop-tools.py).
 * DUNST_HISTORY_JSON / DISKS_LSBLK_JSON read saved dumps instead of live data, DISKS_ALLOW_LOOP=1
 * also lists loop devices, DROPDOWN_KEYS="slash,a,Return" presses those GDK keys inside the panel, one every
 * 250ms (all for tests, nothing is sent to the compositor).
 *
 * Build: make -C ~/.config/waybar/dropdown
 */
#include <gtk/gtk.h>
#include <gtk-layer-shell.h>
#include <json-glib/json-glib.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <glib/gstdio.h>
#include <signal.h>
#include <sys/wait.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define BAR_BOTTOM 36 /* bar margin 6 + height 26 + a 4px gap */
#define SIDE 6        /* window gap, equals the bar block edge */

static const char *CSS =
    "window.dropdown { background-color: transparent; }"
    ".panel { background-color: alpha(@window_bg_color, 0.96); border: 1px solid @borders; border-radius: 0; }"
    ".panel, .panel * { font-family: 'JetBrainsMono Nerd Font'; font-size: 12px; }"
    ".panel.clip, .panel.clip * { font-size: 13px; }"
    ".panel.clip .head { padding: 10px 12px; }"
    ".panel.clip button.row { padding: 8px 12px; }"
    ".panel.clip .hint { font-size: 11px; padding: 6px 12px; }"
    ".panel.clip entry.search { padding: 8px 12px; }"
    ".head { padding: 7px 10px; border-bottom: 1px solid @borders; font-weight: bold; }"
    ".dim { color: @theme_unfocused_fg_color; }"
    ".meta { font-size: 10px; }"
    ".hint { font-size: 10px; color: @theme_unfocused_fg_color; padding: 4px 10px; border-top: 1px solid @borders; }"
    ".empty { padding: 18px 10px; color: @theme_unfocused_fg_color; }"
    "button.row { border-radius: 0; box-shadow: none; background-image: none; background-color: transparent;"
    "  border: none; text-shadow: none; padding: 5px 10px; min-height: 0; }"
    "button.row label { color: @theme_fg_color; font-weight: normal; }"
    "button.row label.dim { color: @theme_unfocused_fg_color; }"
    "button.row label.bold { font-weight: bold; }"
    "button.row label.star { color: @accent_bg_color; }"
    "button.row:hover, button.row:focus { background-color: @accent_bg_color; }"
    "button.row:hover label, button.row:focus label { color: @accent_fg_color; }"
    "scrolledwindow undershoot, scrolledwindow overshoot { background: none; }"
    "entry.search { border-radius: 0; box-shadow: none; background-image: none; background-color: transparent;"
    "  border: none; border-bottom: 1px solid @borders; padding: 6px 10px; min-height: 0;"
    "  color: @theme_fg_color; caret-color: @accent_bg_color; }"
    ".scrim { background-color: alpha(@window_bg_color, 0.82); }"
    "button.pbtn { border-radius: 0; box-shadow: none; background-image: none; text-shadow: none; min-height: 0;"
    "  background-color: mix(@window_bg_color, @theme_fg_color, 0.07); border: 1px solid @borders; padding: 0; }"
    "button.pbtn label { color: @theme_fg_color; font-family: 'JetBrainsMono Nerd Font'; }"
    "button.pbtn .glyph { font-size: 38px; }"
    "button.pbtn .name { font-size: 12px; }"
    "button.pbtn .num { font-size: 10px; color: @theme_unfocused_fg_color; }"
    "button.pbtn:hover, button.pbtn:focus { background-color: @accent_bg_color; border-color: @accent_bg_color; }"
    "button.pbtn:hover label, button.pbtn:focus label { color: @accent_fg_color; }";

static GtkWidget *win;
static int last_hist = -1;
static void rebuild(void);

typedef struct {
    GtkWidget *fixed, *holder;
    const char *kind;
    int width;
} App;
static App app;

/* ------------------------------------------------------------------ helpers */

static char *run(const char *cmd)
{
    char *out = NULL;
    if (!g_spawn_command_line_sync(cmd, &out, NULL, NULL, NULL)) return NULL;
    return out;
}

static char *load_json(const char *env, const char *cmd)
{
    const char *path = g_getenv(env);
    if (path) {
        char *s = NULL;
        g_file_get_contents(path, &s, NULL, NULL);
        return s;
    }
    return run(cmd);
}

static void spawn(char **argv)
{
    g_spawn_async(NULL, argv, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
                  NULL, NULL, NULL, NULL);
}

/* tell the waybar bell to recount right now (custom/notif has "signal": 8) */
static void signal_bar(void)
{
    char *a[] = {"pkill", "-RTMIN+8", "-x", "waybar", NULL};
    spawn(a);
}

/* strip markup tags, collapse whitespace */
static char *clean(const char *s)
{
    GString *o = g_string_new(NULL);
    gboolean tag = FALSE, space = TRUE;
    for (; s && *s; s++) {
        if (*s == '<') { tag = TRUE; continue; }
        if (*s == '>' && tag) { tag = FALSE; continue; }
        if (tag) continue;
        if (g_ascii_isspace(*s)) { if (!space) g_string_append_c(o, ' '); space = TRUE; continue; }
        g_string_append_c(o, *s);
        space = FALSE;
    }
    while (o->len && o->str[o->len - 1] == ' ') g_string_truncate(o, o->len - 1);
    return g_string_free(o, FALSE);
}

/* dunst wraps every field as {"data": value, "type": ...} */
static JsonNode *field(JsonObject *o, const char *k)
{
    JsonObject *w = json_object_has_member(o, k) ? json_object_get_object_member(o, k) : NULL;
    return w && json_object_has_member(w, "data") ? json_object_get_member(w, "data") : NULL;
}

static gint64 node_int(JsonNode *n)
{
    if (!n || JSON_NODE_HOLDS_NULL(n)) return 0;
    GValue v = G_VALUE_INIT;
    json_node_get_value(n, &v);
    gint64 r = 0;
    if (G_VALUE_HOLDS_INT64(&v)) r = g_value_get_int64(&v);
    else if (G_VALUE_HOLDS_BOOLEAN(&v)) r = g_value_get_boolean(&v);
    else if (G_VALUE_HOLDS_STRING(&v)) r = g_ascii_strtoll(g_value_get_string(&v), NULL, 10);
    g_value_unset(&v);
    return r;
}

static char *node_str(JsonNode *n)
{
    if (!n || JSON_NODE_HOLDS_NULL(n) || !JSON_NODE_HOLDS_VALUE(n)) return g_strdup("");
    const char *s = json_node_get_string(n);
    return g_strdup(s ? s : "");
}

static GtkWidget *label(const char *text, const char *c1, const char *c2, int chars)
{
    GtkWidget *l = gtk_label_new(text);
    gtk_label_set_xalign(GTK_LABEL(l), 0);
    gtk_label_set_ellipsize(GTK_LABEL(l), PANGO_ELLIPSIZE_END);
    gtk_label_set_max_width_chars(GTK_LABEL(l), chars);
    GtkStyleContext *sc = gtk_widget_get_style_context(l);
    if (c1) gtk_style_context_add_class(sc, c1);
    if (c2) gtk_style_context_add_class(sc, c2);
    return l;
}

static GtkWidget *row_button(GtkWidget *inner)
{
    GtkWidget *b = gtk_button_new();
    gtk_button_set_relief(GTK_BUTTON(b), GTK_RELIEF_NONE);
    gtk_style_context_add_class(gtk_widget_get_style_context(b), "row");
    gtk_container_add(GTK_CONTAINER(b), inner);
    return b;
}

static GtkWidget *find_row(GtkWidget *w)
{
    if (GTK_IS_BUTTON(w) && (gtk_style_context_has_class(gtk_widget_get_style_context(w), "row") || gtk_style_context_has_class(gtk_widget_get_style_context(w), "pbtn"))) return w;
    if (GTK_IS_CONTAINER(w)) {
        GList *ch = gtk_container_get_children(GTK_CONTAINER(w));
        for (GList *l = ch; l; l = l->next) {
            GtkWidget *r = find_row(l->data);
            if (r) { g_list_free(ch); return r; }
        }
        g_list_free(ch);
    }
    return NULL;
}

static void collect_rows(GtkWidget *w, GPtrArray *out)
{
    if (GTK_IS_BUTTON(w) && gtk_style_context_has_class(gtk_widget_get_style_context(w), "row")) {
        g_ptr_array_add(out, w);
        return;
    }
    if (GTK_IS_CONTAINER(w)) {
        GList *ch = gtk_container_get_children(GTK_CONTAINER(w));
        for (GList *l = ch; l; l = l->next) collect_rows(l->data, out);
        g_list_free(ch);
    }
}

/* ------------------------------------------------------------------ notifs */

static void on_show_again(GtkButton *b, gpointer id)
{
    (void)b;
    char *argv[] = {"dunstctl", "history-pop", (char *)id, NULL};
    g_spawn_sync(NULL, argv, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
                 NULL, NULL, NULL, NULL, NULL, NULL);
    signal_bar();
    gtk_main_quit();
}

static gboolean refresh_idle(gpointer unused)
{
    (void)unused;
    rebuild();
    return G_SOURCE_REMOVE;
}

/* right click on a notif: remove just that one from history */
static gboolean on_row_press(GtkWidget *w, GdkEventButton *e, gpointer id)
{
    (void)w;
    if (e->button != 3) return FALSE;
    char *argv[] = {"dunstctl", "history-rm", (char *)id, NULL};
    g_spawn_sync(NULL, argv, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
                 NULL, NULL, NULL, NULL, NULL, NULL);
    g_idle_add(refresh_idle, NULL);
    return TRUE;
}

static void build_notif(GtkWidget *box)
{
    char *raw = load_json("DUNST_HISTORY_JSON", "dunstctl history");
    JsonParser *p = json_parser_new();
    JsonArray *items = NULL;
    if (raw && json_parser_load_from_data(p, raw, -1, NULL)) {
        JsonObject *root = json_node_get_object(json_parser_get_root(p));
        JsonArray *data = root ? json_object_get_array_member(root, "data") : NULL;
        items = data && json_array_get_length(data) ? json_array_get_array_element(data, 0) : NULL;
    }
    guint n = items ? json_array_get_length(items) : 0;

    double up = 0;
    char *upt = NULL;
    if (g_file_get_contents("/proc/uptime", &upt, NULL, NULL)) up = g_ascii_strtod(upt, NULL) * 1e6;
    g_free(upt);

    char *title = g_strdup_printf("Notifs (%u)", n);
    GtkWidget *head = label(title, "head", NULL, 40);
    g_free(title);
    gtk_box_pack_start(GTK_BOX(box), head, FALSE, FALSE, 0);

    if (!n) {
        gtk_box_pack_start(GTK_BOX(box), label("No notifs", "empty", NULL, 40), FALSE, FALSE, 0);
    } else {
        GtkWidget *sw = gtk_scrolled_window_new(NULL, NULL);
        gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(sw), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
        GtkWidget *list = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
        for (guint i = 0; i < n; i++) {
            JsonObject *o = json_array_get_object_element(items, i);
            char *a = clean(node_str(field(o, "appname")));
            char *s = clean(node_str(field(o, "summary")));
            char *b = clean(node_str(field(o, "body")));
            double secs = MAX(0, (up - (double)node_int(field(o, "timestamp"))) / 1e6);
            char *age = secs < 60 ? g_strdup("now") : secs < 3600 ? g_strdup_printf("%dm", (int)(secs / 60))
                       : secs < 86400 ? g_strdup_printf("%dh", (int)(secs / 3600)) : g_strdup_printf("%dd", (int)(secs / 86400));
            char *meta = g_strdup_printf("%s  ·  %s", a, age);

            GtkWidget *inner = gtk_box_new(GTK_ORIENTATION_VERTICAL, 1);
            gtk_box_pack_start(GTK_BOX(inner), label(meta, "dim", "meta", 30), FALSE, FALSE, 0);
            gtk_box_pack_start(GTK_BOX(inner), label(s, "bold", NULL, 30), FALSE, FALSE, 0);
            if (*b) gtk_box_pack_start(GTK_BOX(inner), label(b, "dim", NULL, 30), FALSE, FALSE, 0);
            char *idstr = g_strdup_printf("%d", (int)node_int(field(o, "id")));
            GtkWidget *btn = row_button(inner);
            g_object_set_data_full(G_OBJECT(btn), "nid", idstr, g_free);
            g_signal_connect(btn, "clicked", G_CALLBACK(on_show_again), idstr);
            g_signal_connect(btn, "button-press-event", G_CALLBACK(on_row_press), idstr);
            gtk_box_pack_start(GTK_BOX(list), btn, FALSE, FALSE, 0);
            g_free(a); g_free(s); g_free(b); g_free(age); g_free(meta);
        }
        gtk_container_set_focus_vadjustment(GTK_CONTAINER(list), gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(sw)));
        gtk_container_add(GTK_CONTAINER(sw), list);
        /* as tall as the rows need, up to a cap */
        gint nat = 0;
        gtk_widget_show_all(list);
        gtk_widget_get_preferred_height_for_width(list, app.width, NULL, &nat);
        gtk_scrolled_window_set_min_content_height(GTK_SCROLLED_WINDOW(sw), MIN(nat, 420));
        gtk_box_pack_start(GTK_BOX(box), sw, TRUE, TRUE, 0);
    }
    gtk_box_pack_end(GTK_BOX(box), label("↵ show  ·  c clear  ·  x del  ·  d dnd", "hint", NULL, 50), FALSE, FALSE, 0);
    g_object_unref(p);
    g_free(raw);
}

/* ------------------------------------------------------------------ drives */

typedef struct { char *path, *disk, *label, *mp; } Drive;
static GPtrArray *drive_list;

static void on_drive(GtkButton *b, gpointer d_)
{
    (void)b;
    Drive *d = d_;
    char *argv[] = {"sh", "-c",
        "command -v udisksctl >/dev/null || { notify-send -u low Drives 'Install udisks2 to mount drives'; exit; }; "
        "out=$(udisksctl \"$0\" -b \"$1\" 2>&1); notify-send -u low Drives \"$out\"",
        (char *)(*d->mp ? "unmount" : "mount"), d->path, NULL};
    spawn(argv);
    gtk_main_quit();
}

static void eject(Drive *d)
{
    GPtrArray *a = g_ptr_array_new();
    const char *script =
        "disk=$1; shift; for p in \"$@\"; do udisksctl unmount -b \"$p\" >/dev/null 2>&1; done; "
        "out=$(udisksctl power-off -b \"$disk\" 2>&1) && out='Safe to remove'; notify-send -u low Drives \"$out\"";
    g_ptr_array_add(a, "sh"); g_ptr_array_add(a, "-c"); g_ptr_array_add(a, (gpointer)script);
    g_ptr_array_add(a, "sh"); g_ptr_array_add(a, d->disk);
    for (guint i = 0; i < drive_list->len; i++) {
        Drive *o = g_ptr_array_index(drive_list, i);
        if (!strcmp(o->disk, d->disk) && *o->mp) g_ptr_array_add(a, o->path);
    }
    g_ptr_array_add(a, NULL);
    spawn((char **)a->pdata);
    gtk_main_quit();
}

static void build_disks(GtkWidget *box)
{
    drive_list = g_ptr_array_new();
    char *raw = load_json("DISKS_LSBLK_JSON", "lsblk -J -b -o NAME,PATH,LABEL,SIZE,FSTYPE,MOUNTPOINTS,RM,HOTPLUG,TRAN,TYPE,MODEL");
    JsonParser *p = json_parser_new();
    gboolean loop_ok = g_getenv("DISKS_ALLOW_LOOP") != NULL;
    if (raw && json_parser_load_from_data(p, raw, -1, NULL)) {
        JsonObject *root = json_node_get_object(json_parser_get_root(p));
        JsonArray *devs = json_object_get_array_member(root, "blockdevices");
        for (guint i = 0; devs && i < json_array_get_length(devs); i++) {
            JsonObject *d = json_array_get_object_element(devs, i);
            char *tran = node_str(json_object_get_member(d, "tran"));
            char *type = node_str(json_object_get_member(d, "type"));
            gboolean rem = node_int(json_object_get_member(d, "rm")) || node_int(json_object_get_member(d, "hotplug"))
                           || !strcmp(tran, "usb") || (loop_ok && !strcmp(type, "loop"));
            g_free(tran); g_free(type);
            if (!rem) continue;
            JsonArray *kids = json_object_has_member(d, "children") ? json_object_get_array_member(d, "children") : NULL;
            guint nk = kids ? json_array_get_length(kids) : 0;
            for (guint k = 0; k < MAX(nk, 1); k++) {
                JsonObject *c = nk ? json_array_get_object_element(kids, k) : d;
                char *fs = node_str(json_object_get_member(c, "fstype"));
                if (!*fs) { g_free(fs); continue; }
                Drive *dr = g_new0(Drive, 1);
                dr->path = node_str(json_object_get_member(c, "path"));
                dr->disk = node_str(json_object_get_member(d, "path"));
                char *lab = node_str(json_object_get_member(c, "label"));
                dr->label = *lab ? lab : node_str(json_object_get_member(c, "name"));
                if (*lab) {} else g_free(lab);
                dr->mp = g_strdup("");
                JsonNode *mps = json_object_get_member(c, "mountpoints");
                if (mps && JSON_NODE_HOLDS_ARRAY(mps)) {
                    JsonArray *ma = json_node_get_array(mps);
                    for (guint m = 0; m < json_array_get_length(ma); m++) {
                        char *s = node_str(json_array_get_element(ma, m));
                        if (*s) { g_free(dr->mp); dr->mp = s; break; }
                        g_free(s);
                    }
                }
                double sz = (double)node_int(json_object_get_member(c, "size"));
                char *size = sz >= 1073741824 ? g_strdup_printf("%.1f GiB", sz / 1073741824) : g_strdup_printf("%.0f MiB", sz / 1048576);
                char *meta = g_strdup_printf("%s  ·  %s  ·  %s", size, fs, *dr->mp ? "mounted" : "not mounted");
                GtkWidget *inner = gtk_box_new(GTK_ORIENTATION_VERTICAL, 1);
                gtk_box_pack_start(GTK_BOX(inner), label(dr->label, "bold", NULL, 28), FALSE, FALSE, 0);
                gtk_box_pack_start(GTK_BOX(inner), label(meta, "dim", "meta", 28), FALSE, FALSE, 0);
                GtkWidget *btn = row_button(inner);
                g_object_set_data(G_OBJECT(btn), "drive", dr);
                g_signal_connect(btn, "clicked", G_CALLBACK(on_drive), dr);
                g_ptr_array_add(drive_list, dr);
                gtk_box_pack_start(GTK_BOX(box), btn, FALSE, FALSE, 0);
                g_free(size); g_free(meta); g_free(fs);
            }
        }
    }
    GtkWidget *head = label("Drives", "head", NULL, 40);
    gtk_box_pack_start(GTK_BOX(box), head, FALSE, FALSE, 0);
    gtk_box_reorder_child(GTK_BOX(box), head, 0);
    if (!drive_list->len) gtk_box_pack_start(GTK_BOX(box), label("No removable drives", "empty", NULL, 40), FALSE, FALSE, 0);
    gtk_box_pack_end(GTK_BOX(box), label("↵ mount/umount  ·  e eject", "hint", NULL, 30), FALSE, FALSE, 0);
    g_object_unref(p);
    g_free(raw);
}

/* ------------------------------------------------------------------ clipboard */

#define CLIP_W 680
#define CLIP_H 480
#define THUMB_W 120
#define THUMB_H 56
#define CLIP_IMAGES 30 /* history images decoded per open, the rest show as text */
#define CLIP_HINT "↵ copy  ·  / search  ·  s star  ·  x del  ·  w wipe"

typedef struct {
    gboolean fav, image;
    char *line; /* history: the "id<TAB>preview" line from cliphist, favorite: "mime<TAB>base64" */
    char *key, *hay;
} Clip;

static GPtrArray *clips;
static GtkWidget *clip_search, *clip_hint;
static gboolean searching, wipe_armed;
static char *clip_filter;
static int ld_w, ld_h;

static void clip_free(gpointer p)
{
    Clip *c = p;
    g_free(c->line); g_free(c->key); g_free(c->hay); g_free(c);
}

/* write all of in to a child, read all of its stdout. NULL when it could not start. */
static guchar *run_feed(char **argv, const char *in, gsize inlen, gsize *outlen)
{
    gint in_fd = -1, out_fd = -1;
    GPid pid;
    if (!g_spawn_async_with_pipes(NULL, argv, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_DO_NOT_REAP_CHILD | G_SPAWN_STDERR_TO_DEV_NULL,
                                  NULL, NULL, &pid, &in_fd, &out_fd, NULL, NULL))
        return NULL;
    for (gsize off = 0; off < inlen;) {
        ssize_t n = write(in_fd, in + off, inlen - off);
        if (n <= 0) break;
        off += (gsize)n;
    }
    close(in_fd);
    GByteArray *a = g_byte_array_new();
    guchar buf[65536];
    ssize_t n;
    while ((n = read(out_fd, buf, sizeof buf)) > 0) g_byte_array_append(a, buf, (guint)n);
    close(out_fd);
    int st;
    waitpid(pid, &st, 0);
    g_spawn_close_pid(pid);
    if (outlen) *outlen = a->len;
    guchar z = 0;
    g_byte_array_append(a, &z, 1);
    return g_byte_array_free(a, FALSE);
}

/* start a child with data on stdin and leave it running (wl-copy forks into the background) */
static void spawn_feed(char **argv, const char *in, gsize inlen)
{
    gint in_fd = -1;
    if (!g_spawn_async_with_pipes(NULL, argv, NULL,
                                  G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
                                  NULL, NULL, NULL, &in_fd, NULL, NULL, NULL))
        return;
    for (gsize off = 0; off < inlen;) {
        ssize_t n = write(in_fd, in + off, inlen - off);
        if (n <= 0) break;
        off += (gsize)n;
    }
    close(in_fd);
}

static char *fav_path(void) { return g_build_filename(g_get_user_state_dir(), "clipboard", "favorites", NULL); }
static char *thumb_dir(void) { return g_build_filename(g_get_user_cache_dir(), "clipboard-thumbs", NULL); }

static GPtrArray *fav_read(void)
{
    GPtrArray *a = g_ptr_array_new_with_free_func(g_free);
    char *path = fav_path(), *txt = NULL;
    if (g_file_get_contents(path, &txt, NULL, NULL)) {
        char **ls = g_strsplit(txt, "\n", -1);
        for (char **l = ls; *l; l++)
            if (strchr(*l, '\t')) g_ptr_array_add(a, g_strdup(*l));
        g_strfreev(ls);
    }
    g_free(txt); g_free(path);
    return a;
}

static void fav_write(GPtrArray *a)
{
    char *path = fav_path(), *dir = g_path_get_dirname(path);
    g_mkdir_with_parents(dir, 0700);
    GString *o = g_string_new(NULL);
    for (guint i = 0; i < a->len; i++) { g_string_append(o, g_ptr_array_index(a, i)); g_string_append_c(o, '\n'); }
    g_file_set_contents(path, o->str, (gssize)o->len, NULL);
    g_chmod(path, 0600);
    g_string_free(o, TRUE);
    g_free(dir); g_free(path);
}

static void fav_remove(const char *line)
{
    GPtrArray *a = fav_read();
    for (guint i = 0; i < a->len; i++)
        if (!strcmp(g_ptr_array_index(a, i), line)) { g_ptr_array_remove_index(a, i); break; }
    fav_write(a);
    g_ptr_array_free(a, TRUE);
}

static void on_size_prepared(GdkPixbufLoader *l, gint w, gint h, gpointer u)
{
    (void)u;
    ld_w = w; ld_h = h;
    double sc = MIN(THUMB_W / (double)w, THUMB_H / (double)h);
    if (sc > 1) sc = 1;
    gdk_pixbuf_loader_set_size(l, MAX(1, (int)(w * sc)), MAX(1, (int)(h * sc)));
}

/* a thumbnail from image bytes; ld_w/ld_h end up as the original size. NULL if it is not an image. */
static GdkPixbuf *thumb_from_bytes(const guchar *d, gsize n)
{
    GdkPixbufLoader *l = gdk_pixbuf_loader_new();
    g_signal_connect(l, "size-prepared", G_CALLBACK(on_size_prepared), NULL);
    GdkPixbuf *pb = NULL;
    ld_w = ld_h = 0;
    if (gdk_pixbuf_loader_write(l, d, n, NULL) && gdk_pixbuf_loader_close(l, NULL)) {
        pb = gdk_pixbuf_loader_get_pixbuf(l);
        if (pb) g_object_ref(pb);
    } else {
        gdk_pixbuf_loader_close(l, NULL);
    }
    g_object_unref(l);
    return pb;
}

/* one line of text from clipboard data: valid UTF-8, whitespace collapsed */
static char *oneline(const char *s, gsize len)
{
    char *v = g_utf8_make_valid(s, (gssize)MIN(len, 600));
    GString *o = g_string_new(NULL);
    gboolean space = TRUE;
    for (const char *p = v; *p; p++) {
        if (g_ascii_isspace(*p)) { if (!space) g_string_append_c(o, ' '); space = TRUE; continue; }
        g_string_append_c(o, *p);
        space = FALSE;
    }
    while (o->len && o->str[o->len - 1] == ' ') g_string_truncate(o, o->len - 1);
    g_free(v);
    return g_string_free(o, FALSE);
}

static void on_clip_copy(GtkButton *b, gpointer c_)
{
    (void)b;
    Clip *c = c_;
    if (c->fav) {
        char *tab = strchr(c->line, '\t');
        char *mime = g_strndup(c->line, (gsize)(tab - c->line));
        gsize n = 0;
        guchar *data = g_base64_decode(tab + 1, &n);
        char *argv[] = {"wl-copy", "--type", mime, NULL};
        spawn_feed(argv, (const char *)data, n);
        g_free(data); g_free(mime);
    } else {
        char *argv[] = {"sh", "-c", "cliphist decode | wl-copy", NULL};
        spawn_feed(argv, c->line, strlen(c->line));
    }
    gtk_main_quit();
}

static Clip *clip_of(GtkWidget *w) { return w ? g_object_get_data(G_OBJECT(w), "clip") : NULL; }

static void clip_delete(Clip *c)
{
    if (c->fav) {
        fav_remove(c->line);
    } else {
        char *argv[] = {"cliphist", "delete", NULL};
        g_free(run_feed(argv, c->line, strlen(c->line), NULL));
    }
    g_idle_add(refresh_idle, NULL);
}

static void clip_star(Clip *c)
{
    if (c->fav) {
        fav_remove(c->line);
    } else {
        char *argv[] = {"cliphist", "decode", NULL};
        gsize n = 0;
        guchar *data = run_feed(argv, c->line, strlen(c->line), &n);
        if (data && n) {
            gboolean unc;
            char *ct = g_content_type_guess(NULL, data, n, &unc);
            char *mime = g_content_type_get_mime_type(ct);
            char *use = mime && g_str_has_prefix(mime, "image/") ? g_strdup(mime) : g_strdup("text/plain");
            char *b64 = g_base64_encode(data, n);
            char *line = g_strdup_printf("%s\t%s", use, b64);
            GPtrArray *a = fav_read();
            gboolean have = FALSE;
            for (guint i = 0; i < a->len; i++) if (!strcmp(g_ptr_array_index(a, i), line)) have = TRUE;
            if (!have) { g_ptr_array_add(a, line); line = NULL; }
            fav_write(a);
            g_ptr_array_free(a, TRUE);
            g_free(line); g_free(b64); g_free(use); g_free(mime); g_free(ct);
        }
        g_free(data);
    }
    g_idle_add(refresh_idle, NULL);
}

static gboolean on_clip_press(GtkWidget *w, GdkEventButton *e, gpointer c_)
{
    (void)w;
    if (e->button != 3) return FALSE;
    clip_delete(c_);
    return TRUE;
}

static GtkWidget *clip_row(Clip *c, const char *text, GdkPixbuf *thumb)
{
    GtkWidget *h = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10);
    GtkWidget *star = label(c->fav ? "★" : "", "star", NULL, 2);
    gtk_widget_set_size_request(star, 14, -1);
    gtk_box_pack_start(GTK_BOX(h), star, FALSE, FALSE, 0);
    if (thumb) gtk_box_pack_start(GTK_BOX(h), gtk_image_new_from_pixbuf(thumb), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(h), label(text, thumb || c->image ? "dim" : NULL, NULL, 70), TRUE, TRUE, 0);
    GtkWidget *btn = row_button(h);
    gtk_widget_set_halign(h, GTK_ALIGN_FILL);
    g_object_set_data_full(G_OBJECT(btn), "nid", g_strdup(c->key), g_free);
    g_object_set_data(G_OBJECT(btn), "clip", c);
    g_signal_connect(btn, "clicked", G_CALLBACK(on_clip_copy), c);
    g_signal_connect(btn, "button-press-event", G_CALLBACK(on_clip_press), c);
    return btn;
}

static void clip_add(GtkWidget *list, Clip *c, const char *text, GdkPixbuf *thumb)
{
    c->hay = g_utf8_strdown(text, -1);
    g_ptr_array_add(clips, c);
    gtk_box_pack_start(GTK_BOX(list), clip_row(c, text, thumb), FALSE, FALSE, 0);
}

static void clip_apply_filter(void)
{
    if (!clip_search) return;
    char *q = g_utf8_strdown(gtk_entry_get_text(GTK_ENTRY(clip_search)), -1);
    GPtrArray *rows = g_ptr_array_new();
    collect_rows(app.holder, rows);
    for (guint i = 0; i < rows->len; i++) {
        Clip *c = clip_of(g_ptr_array_index(rows, i));
        gtk_widget_set_visible(g_ptr_array_index(rows, i), !*q || (c && strstr(c->hay, q)));
    }
    g_ptr_array_free(rows, TRUE);
    g_free(q);
}

static void on_search_changed(GtkEditable *e, gpointer u)
{
    (void)e; (void)u;
    g_free(clip_filter);
    clip_filter = g_strdup(gtk_entry_get_text(GTK_ENTRY(clip_search)));
    clip_apply_filter();
}

static void clip_set_hint(gboolean armed)
{
    wipe_armed = armed;
    if (clip_hint) gtk_label_set_text(GTK_LABEL(clip_hint), armed ? "press w again to wipe  ·  favorites stay" : CLIP_HINT);
}

static GtkWidget *first_visible_row(void)
{
    GPtrArray *rows = g_ptr_array_new();
    GtkWidget *r = NULL;
    collect_rows(app.holder, rows);
    for (guint i = 0; i < rows->len && !r; i++)
        if (gtk_widget_get_visible(g_ptr_array_index(rows, i))) r = g_ptr_array_index(rows, i);
    g_ptr_array_free(rows, TRUE);
    return r;
}

static void clip_search_start(void)
{
    if (!clip_search) return;
    searching = TRUE;
    gtk_widget_show(clip_search);
    gtk_widget_set_can_focus(clip_search, TRUE);
    gtk_widget_grab_focus(clip_search);
}

/* leave the search box: keep the filter and select the first match, or drop the filter */
static void clip_search_stop(gboolean clear)
{
    searching = FALSE;
    if (!clip_search) return;
    gtk_widget_set_can_focus(clip_search, FALSE);
    if (clear || !*gtk_entry_get_text(GTK_ENTRY(clip_search))) {
        gtk_entry_set_text(GTK_ENTRY(clip_search), "");
        gtk_widget_hide(clip_search);
    }
    GtkWidget *r = first_visible_row();
    if (r) gtk_widget_grab_focus(r);
}

/* keys of the clipboard panel, TRUE when handled here */
static gboolean clip_key(GdkEventKey *e)
{
    if (searching) {
        switch (e->keyval) {
        case GDK_KEY_Escape: clip_search_stop(TRUE); return TRUE;
        case GDK_KEY_Return: case GDK_KEY_KP_Enter: case GDK_KEY_Down: clip_search_stop(FALSE); return TRUE;
        }
        return FALSE; /* the rest is typed into the box */
    }
    if (e->keyval == GDK_KEY_w) {
        if (wipe_armed) {
            char *argv[] = {"cliphist", "wipe", NULL};
            g_free(run_feed(argv, NULL, 0, NULL));
            wipe_armed = FALSE;
            g_idle_add(refresh_idle, NULL);
        } else {
            clip_set_hint(TRUE);
        }
        return TRUE;
    }
    if (wipe_armed) clip_set_hint(FALSE);
    Clip *c = clip_of(gtk_window_get_focus(GTK_WINDOW(win)));
    switch (e->keyval) {
    case GDK_KEY_slash: clip_search_start(); return TRUE;
    case GDK_KEY_s: case GDK_KEY_m: if (c) clip_star(c); return TRUE;
    case GDK_KEY_x: case GDK_KEY_Delete: if (c) clip_delete(c); return TRUE;
    case GDK_KEY_Escape:
        if (clip_search && gtk_widget_get_visible(clip_search)) { clip_search_stop(TRUE); return TRUE; }
        break;
    }
    return FALSE;
}

/* after the panel is shown: put the filter back (a rebuild keeps it) */
static void clip_finish(void)
{
    gtk_widget_hide(clip_search);
    if (clip_filter && *clip_filter) {
        gtk_entry_set_text(GTK_ENTRY(clip_search), clip_filter);
        gtk_widget_show(clip_search);
    }
    clip_apply_filter();
}

static void build_clip(GtkWidget *box)
{
    if (clips) g_ptr_array_free(clips, TRUE);
    clips = g_ptr_array_new_with_free_func(clip_free);
    clip_search = clip_hint = NULL; /* the old panel is gone, clip_filter kept what was typed */

    GtkWidget *head = label("", "head", NULL, 60);
    gtk_box_pack_start(GTK_BOX(box), head, FALSE, FALSE, 0);
    clip_search = gtk_entry_new();
    gtk_style_context_add_class(gtk_widget_get_style_context(clip_search), "search");
    gtk_entry_set_placeholder_text(GTK_ENTRY(clip_search), "Search");
    gtk_widget_set_no_show_all(clip_search, TRUE);
    gtk_widget_set_can_focus(clip_search, FALSE);
    g_signal_connect(clip_search, "changed", G_CALLBACK(on_search_changed), NULL);
    gtk_box_pack_start(GTK_BOX(box), clip_search, FALSE, FALSE, 0);

    GtkWidget *list = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    char *tdir = thumb_dir();
    g_mkdir_with_parents(tdir, 0700);
    GHashTable *ids = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, NULL);
    gboolean have_tool = g_find_program_in_path("cliphist") != NULL;

    /* favorites first */
    GPtrArray *favs = fav_read();
    for (guint i = 0; i < favs->len; i++) {
        const char *line = g_ptr_array_index(favs, i);
        const char *tab = strchr(line, '\t');
        char *mime = g_strndup(line, (gsize)(tab - line));
        gsize n = 0;
        guchar *data = g_base64_decode(tab + 1, &n);
        Clip *c = g_new0(Clip, 1);
        c->fav = TRUE;
        c->line = g_strdup(line);
        char *md5 = g_compute_checksum_for_string(G_CHECKSUM_MD5, line, -1);
        c->key = g_strdup_printf("f:%s", md5);
        g_free(md5);
        if (g_str_has_prefix(mime, "image/")) {
            c->image = TRUE;
            GdkPixbuf *pb = thumb_from_bytes(data, n);
            char *t = g_strdup_printf("Image  ·  %dx%d", ld_w, ld_h);
            clip_add(list, c, t, pb);
            g_free(t);
            if (pb) g_object_unref(pb);
        } else {
            char *t = oneline((const char *)data, n);
            clip_add(list, c, t, NULL);
            g_free(t);
        }
        g_free(data); g_free(mime);
    }
    g_ptr_array_free(favs, TRUE);

    /* history, newest first */
    char *raw = have_tool ? run("cliphist list") : NULL;
    int images = 0;
    if (raw) {
        char **ls = g_strsplit(raw, "\n", -1);
        for (char **l = ls; *l; l++) {
            char *tab = strchr(*l, '\t');
            if (!tab) continue;
            char *id = g_strndup(*l, (gsize)(tab - *l));
            const char *prev = tab + 1;
            g_hash_table_add(ids, g_strdup(id));
            Clip *c = g_new0(Clip, 1);
            c->line = g_strdup(*l);
            c->key = g_strdup_printf("h:%s", id);
            if (g_str_has_prefix(prev, "[[ binary data ")) {
                c->image = TRUE;
                char *info = g_strdup(prev + 15);
                gsize L = strlen(info);
                if (L > 3 && !strcmp(info + L - 3, " ]]")) info[L - 3] = 0;
                char *t = g_strdup_printf("Image  ·  %s", info);
                GdkPixbuf *pb = NULL;
                char *name = g_strdup_printf("%s.png", id), *tp = g_build_filename(tdir, name, NULL);
                if (g_file_test(tp, G_FILE_TEST_EXISTS)) pb = gdk_pixbuf_new_from_file(tp, NULL);
                if (!pb && images < CLIP_IMAGES) {
                    char *argv[] = {"cliphist", "decode", NULL};
                    gsize n = 0;
                    guchar *data = run_feed(argv, *l, strlen(*l), &n);
                    if (data && n) {
                        pb = thumb_from_bytes(data, n);
                        if (pb) gdk_pixbuf_save(pb, tp, "png", NULL, NULL);
                    }
                    g_free(data);
                }
                if (pb) images++;
                clip_add(list, c, t, pb);
                if (pb) g_object_unref(pb);
                g_free(t); g_free(info); g_free(name); g_free(tp);
            } else {
                char *t = oneline(prev, strlen(prev));
                clip_add(list, c, t, NULL);
                g_free(t);
            }
            g_free(id);
        }
        g_strfreev(ls);
    }
    g_free(raw);

    /* thumbnails of entries that left the history */
    GDir *d = g_dir_open(tdir, 0, NULL);
    const char *fn;
    while (d && (fn = g_dir_read_name(d))) {
        char *stem = g_strndup(fn, strlen(fn) > 4 ? strlen(fn) - 4 : 0);
        if (g_str_has_suffix(fn, ".png") && !g_hash_table_contains(ids, stem)) {
            char *p = g_build_filename(tdir, fn, NULL);
            g_remove(p);
            g_free(p);
        }
        g_free(stem);
    }
    if (d) g_dir_close(d);
    g_hash_table_destroy(ids);
    g_free(tdir);

    char *title = g_strdup_printf("Clipboard (%u)", clips->len);
    gtk_label_set_text(GTK_LABEL(head), title);
    g_free(title);

    if (!clips->len) {
        gtk_widget_destroy(list);
        gtk_box_pack_start(GTK_BOX(box), label(have_tool ? "Nothing copied yet" : "cliphist is not installed", "empty", NULL, 40),
                           FALSE, FALSE, 0);
    } else {
        GtkWidget *sw = gtk_scrolled_window_new(NULL, NULL);
        gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(sw), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
        gtk_container_set_focus_vadjustment(GTK_CONTAINER(list), gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(sw)));
        gtk_container_add(GTK_CONTAINER(sw), list);
        gtk_box_pack_start(GTK_BOX(box), sw, TRUE, TRUE, 0); /* in the box first, so its CSS applies when measuring */
        gint nat = 0;
        gtk_widget_show_all(list);
        gtk_widget_get_preferred_height_for_width(list, app.width, NULL, &nat);
        gtk_scrolled_window_set_min_content_height(GTK_SCROLLED_WINDOW(sw), CLAMP(nat, 260, CLIP_H));
    }
    clip_hint = label(CLIP_HINT, "hint", NULL, 70);
    gtk_box_pack_end(GTK_BOX(box), clip_hint, FALSE, FALSE, 0);
}

/* ------------------------------------------------------------------ power menu */

typedef struct { const char *glyph, *name; guint key; const char *argv[4]; } PowerItem;
static const PowerItem POWER[] = {
    {"\U000F033E", "Lock",     GDK_KEY_o, {"loginctl", "lock-session", NULL, NULL}},
    {"\U000F0343", "Logout",   GDK_KEY_e, {"hyprctl", "dispatch", "hl.dsp.exit()", NULL}},
    {"\U000F04B2", "Suspend",  GDK_KEY_u, {"systemctl", "suspend", NULL, NULL}},
    {"\U000F0709", "Reboot",   GDK_KEY_r, {"systemctl", "reboot", NULL, NULL}},
    {"\U000F0425", "Shutdown", GDK_KEY_s, {"systemctl", "poweroff", NULL, NULL}},
};
#define POWER_N ((int)G_N_ELEMENTS(POWER))

static void power_run(int i)
{
    spawn((char **)POWER[i].argv);
    gtk_main_quit();
}

static void on_power(GtkButton *b, gpointer unused)
{
    (void)unused;
    power_run(GPOINTER_TO_INT(g_object_get_data(G_OBJECT(b), "idx")));
}

static void build_power(GtkWidget *box)
{
    gtk_box_set_spacing(GTK_BOX(box), 12);
    gtk_box_set_homogeneous(GTK_BOX(box), TRUE);
    for (int i = 0; i < POWER_N; i++) {
        GtkWidget *btn = gtk_button_new();
        gtk_style_context_add_class(gtk_widget_get_style_context(btn), "pbtn");
        gtk_widget_set_size_request(btn, 130, 130);
        g_object_set_data(G_OBJECT(btn), "idx", GINT_TO_POINTER(i));
        GtkWidget *col = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
        gtk_widget_set_valign(col, GTK_ALIGN_CENTER);
        GtkWidget *g = gtk_label_new(POWER[i].glyph);
        gtk_style_context_add_class(gtk_widget_get_style_context(g), "glyph");
        GtkWidget *n = gtk_label_new(POWER[i].name);
        gtk_style_context_add_class(gtk_widget_get_style_context(n), "name");
        char num[2] = {(char)POWER[i].key, 0};
        GtkWidget *k = gtk_label_new(num);
        gtk_style_context_add_class(gtk_widget_get_style_context(k), "num");
        gtk_box_pack_start(GTK_BOX(col), g, FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(col), n, FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(col), k, FALSE, FALSE, 0);
        gtk_container_add(GTK_CONTAINER(btn), col);
        g_signal_connect(btn, "clicked", G_CALLBACK(on_power), NULL);
        gtk_box_pack_start(GTK_BOX(box), btn, TRUE, TRUE, 0);
    }
}

/* ------------------------------------------------------------------ window */

static gboolean place(gpointer unused)
{
    (void)unused;
    GdkMonitor *mon = gdk_display_get_monitor(gdk_display_get_default(), 0);
    GdkRectangle g;
    gdk_monitor_get_geometry(mon, &g);
    if (!strcmp(app.kind, "power") || !strcmp(app.kind, "clip")) {
        gint pw, ph;
        gtk_widget_get_preferred_width(app.holder, NULL, &pw);
        gtk_widget_get_preferred_height(app.holder, NULL, &ph);
        gtk_fixed_move(GTK_FIXED(app.fixed), app.holder, (g.width - pw) / 2, (g.height - ph) / 2);
        GtkWidget *f = find_row(app.holder);
        if (f) gtk_widget_grab_focus(f);
        return G_SOURCE_REMOVE;
    }
    double x = g.width - app.width - SIDE;
    char *cur = run("hyprctl cursorpos -j");
    if (cur) {
        JsonParser *p = json_parser_new();
        if (json_parser_load_from_data(p, cur, -1, NULL)) {
            JsonObject *o = json_node_get_object(json_parser_get_root(p));
            if (o && json_object_get_int_member(o, "y") < BAR_BOTTOM + 8) x = json_object_get_int_member(o, "x") - app.width / 2.0;
        }
        g_object_unref(p);
        g_free(cur);
    }
    x = CLAMP(x, SIDE, g.width - app.width - SIDE);
    gtk_fixed_move(GTK_FIXED(app.fixed), app.holder, (int)x, BAR_BOTTOM);
    GtkWidget *first = find_row(app.holder);
    if (first) gtk_widget_grab_focus(first);
    return G_SOURCE_REMOVE;
}

static gboolean on_key(GtkWidget *w, GdkEventKey *e, gpointer unused)
{
    (void)unused;
    if (!strcmp(app.kind, "clip")) {
        if (clip_key(e)) return TRUE;
        if (searching) return FALSE;
    }
    if (!strcmp(app.kind, "power"))
        for (int i = 0; i < POWER_N; i++)
            if (e->keyval == POWER[i].key) { power_run(i); return TRUE; }
    switch (e->keyval) {
    case GDK_KEY_Escape: case GDK_KEY_q: gtk_main_quit(); return TRUE;
    case GDK_KEY_j: case GDK_KEY_l: case GDK_KEY_Down: case GDK_KEY_Right:
        gtk_widget_child_focus(w, GTK_DIR_TAB_FORWARD); return TRUE;
    case GDK_KEY_k: case GDK_KEY_h: case GDK_KEY_Up: case GDK_KEY_Left:
        gtk_widget_child_focus(w, GTK_DIR_TAB_BACKWARD); return TRUE;
    case GDK_KEY_x: case GDK_KEY_Delete:
        if (!strcmp(app.kind, "notif")) {
            GtkWidget *f = gtk_window_get_focus(GTK_WINDOW(w));
            const char *id = f ? g_object_get_data(G_OBJECT(f), "nid") : NULL;
            if (id) {
                char *a[] = {"dunstctl", "history-rm", (char *)id, NULL};
                g_spawn_sync(NULL, a, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
                             NULL, NULL, NULL, NULL, NULL, NULL);
                g_idle_add(refresh_idle, NULL);
            }
            return TRUE;
        }
        break;
    case GDK_KEY_c:
        if (!strcmp(app.kind, "notif")) {
            char *a[] = {"dunstctl", "history-clear", NULL};
            g_spawn_sync(NULL, a, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL,
                         NULL, NULL, NULL, NULL, NULL, NULL);
            signal_bar();
            gtk_main_quit();
            return TRUE;
        }
        break;
    case GDK_KEY_d:
        if (!strcmp(app.kind, "notif")) { char *a[] = {"dunstctl", "set-paused", "toggle", NULL}; spawn(a); gtk_main_quit(); return TRUE; }
        break;
    case GDK_KEY_e:
        if (!strcmp(app.kind, "disks")) {
            Drive *d = g_object_get_data(G_OBJECT(gtk_window_get_focus(GTK_WINDOW(w))), "drive");
            if (d) eject(d);
            return TRUE;
        }
        break;
    }
    return FALSE;
}

/* test aid: press the keys named in DROPDOWN_KEYS inside this window only */
static gboolean press_next(gpointer p)
{
    char ***cur = p;
    if (!**cur) return G_SOURCE_REMOVE;
    guint kv = gdk_keyval_from_name(**cur);
    (*cur)++;
    GdkWindow *gw = gtk_widget_get_window(win);
    GdkSeat *seat = gdk_display_get_default_seat(gdk_display_get_default());
    if (!kv || !gw || !seat) return G_SOURCE_CONTINUE;
    GdkKeymapKey *keys = NULL;
    gint nk = 0;
    GdkEvent *ev = gdk_event_new(GDK_KEY_PRESS);
    ev->key.window = g_object_ref(gw);
    ev->key.send_event = TRUE;
    ev->key.time = GDK_CURRENT_TIME;
    ev->key.keyval = kv;
    if (gdk_keymap_get_entries_for_keyval(gdk_keymap_get_for_display(gdk_display_get_default()), kv, &keys, &nk) && nk) {
        ev->key.hardware_keycode = (guint16)keys[0].keycode;
        ev->key.group = (guint8)keys[0].group;
        ev->key.state = keys[0].level == 1 ? GDK_SHIFT_MASK : 0;
    }
    g_free(keys);
    gdk_event_set_device(ev, gdk_seat_get_keyboard(seat));
    gtk_main_do_event(ev);
    ev->type = GDK_KEY_RELEASE;
    gtk_main_do_event(ev);
    gdk_event_free(ev);
    return G_SOURCE_CONTINUE;
}

static gboolean swallow(GtkWidget *w, GdkEvent *e, gpointer u) { (void)w; (void)e; (void)u; return TRUE; }
static gboolean outside(GtkWidget *w, GdkEvent *e, gpointer u) { (void)w; (void)e; (void)u; gtk_main_quit(); return TRUE; }

/* the same panel already open: close it (toggle); another one: replace it */
static gboolean single_instance(const char *kind)
{
    char *path = g_build_filename(g_get_user_runtime_dir(), "dropdown.pid", NULL);
    char *old = NULL;
    gboolean go = TRUE;
    if (g_file_get_contents(path, &old, NULL, NULL)) {
        int pid = atoi(old);
        char *sp = strchr(old, ' ');
        if (pid > 0 && kill(pid, 0) == 0) {
            kill(pid, SIGTERM);
            if (sp && !strcmp(g_strstrip(sp + 1), kind)) go = FALSE;
        }
    }
    if (go) {
        char *me = g_strdup_printf("%d %s", getpid(), kind);
        g_file_set_contents(path, me, -1, NULL);
        g_free(me);
    }
    g_free(old); g_free(path);
    return go;
}

static void make_panel(void)
{
    gboolean power = !strcmp(app.kind, "power");
    GtkWidget *box = gtk_box_new(power ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, 0);
    if (!power) {
        gtk_style_context_add_class(gtk_widget_get_style_context(box), "panel");
        if (!strcmp(app.kind, "clip")) gtk_style_context_add_class(gtk_widget_get_style_context(box), "clip");
        gtk_widget_set_size_request(box, app.width, -1);
    }
    if (power) build_power(box);
    else if (!strcmp(app.kind, "notif")) build_notif(box);
    else if (!strcmp(app.kind, "clip")) build_clip(box);
    else build_disks(box);
    gtk_container_add(GTK_CONTAINER(app.holder), box);
    gtk_widget_show_all(app.holder);
    if (!strcmp(app.kind, "clip")) clip_finish();
}

/* rebuild the panel in place, keeping the selection on the same notif (or the same position) */
static void rebuild(void)
{
    GPtrArray *rows = g_ptr_array_new();
    collect_rows(app.holder, rows);
    GtkWidget *foc = gtk_window_get_focus(GTK_WINDOW(win));
    char *nid = NULL;
    guint idx = 0;
    for (guint i = 0; i < rows->len; i++)
        if (g_ptr_array_index(rows, i) == foc) {
            idx = i;
            nid = g_strdup(g_object_get_data(G_OBJECT(foc), "nid"));
        }
    g_ptr_array_free(rows, TRUE);

    GtkWidget *old = gtk_bin_get_child(GTK_BIN(app.holder));
    if (old) gtk_widget_destroy(old);
    make_panel();

    rows = g_ptr_array_new();
    collect_rows(app.holder, rows);
    GtkWidget *target = NULL;
    for (guint i = 0; nid && i < rows->len; i++) {
        const char *s = g_object_get_data(g_ptr_array_index(rows, i), "nid");
        if (s && !strcmp(s, nid)) target = g_ptr_array_index(rows, i);
    }
    if (!target && rows->len) target = g_ptr_array_index(rows, MIN(idx, rows->len - 1));
    if (target) gtk_widget_grab_focus(target);
    g_ptr_array_free(rows, TRUE);
    g_free(nid);
    if (!strcmp(app.kind, "clip")) {
        GdkRectangle g;
        gdk_monitor_get_geometry(gdk_display_get_monitor(gdk_display_get_default(), 0), &g);
        gint pw, ph;
        gtk_widget_get_preferred_width(app.holder, NULL, &pw);
        gtk_widget_get_preferred_height(app.holder, NULL, &ph);
        gtk_fixed_move(GTK_FIXED(app.fixed), app.holder, (g.width - pw) / 2, (g.height - ph) / 2);
        return;
    }
    signal_bar();
}

static int count_field(const char *text, const char *key)
{
    const char *p = strstr(text, key);
    return p ? atoi(p + strlen(key)) : 0;
}

/* notif panel: new notifications are moved straight into history and shown at once */
static gboolean tick(gpointer unused)
{
    (void)unused;
    char *c = run("dunstctl count");
    if (!c) return G_SOURCE_CONTINUE;
    gboolean arrived = FALSE;
    if (count_field(c, "displayed:") > 0 || count_field(c, "Waiting:") > 0) {
        g_free(run("dunstctl close-all"));
        g_free(c);
        c = run("dunstctl count");
        arrived = TRUE;
    }
    int hist = c ? count_field(c, "History:") : last_hist;
    g_free(c);
    if (arrived || hist != last_hist) {
        last_hist = hist;
        rebuild();
    }
    return G_SOURCE_CONTINUE;
}

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "notif") && strcmp(argv[1], "disks") && strcmp(argv[1], "power") && strcmp(argv[1], "clip"))) {
        fprintf(stderr, "usage: dropdown notif|disks|power|clip\n");
        return 2;
    }
    app.kind = argv[1];
    if (!single_instance(app.kind)) return 0;
    signal(SIGPIPE, SIG_IGN);
    gtk_init(&argc, &argv);

    GtkCssProvider *css = gtk_css_provider_new();
    gtk_css_provider_load_from_data(css, CSS, -1, NULL);
    gtk_style_context_add_provider_for_screen(gdk_screen_get_default(), GTK_STYLE_PROVIDER(css),
                                              GTK_STYLE_PROVIDER_PRIORITY_USER + 1);

    win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_style_context_add_class(gtk_widget_get_style_context(win), "dropdown");
    if (!strcmp(app.kind, "power")) gtk_style_context_add_class(gtk_widget_get_style_context(win), "power");
    gtk_widget_set_app_paintable(win, TRUE);
    GdkVisual *vis = gdk_screen_get_rgba_visual(gdk_screen_get_default());
    if (vis) gtk_widget_set_visual(win, vis);
    gtk_layer_init_for_window(GTK_WINDOW(win));
    gtk_layer_set_namespace(GTK_WINDOW(win), "dropdown");
    gtk_layer_set_layer(GTK_WINDOW(win), GTK_LAYER_SHELL_LAYER_OVERLAY);
    gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_TOP, TRUE);
    gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_BOTTOM, TRUE);
    gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_LEFT, TRUE);
    gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_RIGHT, TRUE);
    gtk_layer_set_exclusive_zone(GTK_WINDOW(win), -1);
    gtk_layer_set_keyboard_mode(GTK_WINDOW(win), GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE);

    GtkWidget *catcher = gtk_event_box_new();
    if (!strcmp(app.kind, "power")) {
        gtk_event_box_set_visible_window(GTK_EVENT_BOX(catcher), TRUE);
        gtk_style_context_add_class(gtk_widget_get_style_context(catcher), "scrim");
    } else {
        gtk_event_box_set_visible_window(GTK_EVENT_BOX(catcher), FALSE);
    }
    g_signal_connect(catcher, "button-press-event", G_CALLBACK(outside), NULL);
    gtk_container_add(GTK_CONTAINER(win), catcher);
    app.fixed = gtk_fixed_new();
    gtk_container_add(GTK_CONTAINER(catcher), app.fixed);
    app.holder = gtk_event_box_new();
    g_signal_connect(app.holder, "button-press-event", G_CALLBACK(swallow), NULL);
    gtk_fixed_put(GTK_FIXED(app.fixed), app.holder, 0, BAR_BOTTOM);

    app.width = !strcmp(app.kind, "notif") ? 270 : !strcmp(app.kind, "clip") ? CLIP_W : 240;
    make_panel();

    g_signal_connect(win, "key-press-event", G_CALLBACK(on_key), NULL);
    g_signal_connect(win, "destroy", G_CALLBACK(gtk_main_quit), NULL);
    gtk_widget_show_all(win);
    g_idle_add(place, NULL);
    if (!strcmp(app.kind, "notif") && !g_getenv("DUNST_HISTORY_JSON")) {
        char *c = run("dunstctl count");
        if (c) last_hist = count_field(c, "History:");
        g_free(c);
        g_timeout_add(150, tick, NULL);
    }
    if (g_getenv("DROPDOWN_KEYS")) {
        static char **keys, **cur;
        keys = g_strsplit(g_getenv("DROPDOWN_KEYS"), ",", -1);
        cur = keys;
        g_timeout_add(250, press_next, &cur);
    }
    gtk_main();
    return 0;
}
