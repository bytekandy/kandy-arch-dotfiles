/*
 * dropdown - small panels that hang off the waybar: notification history and removable drives.
 *
 *   dropdown notif | disks
 *
 * The panel sits under the bar, centred on the spot that was clicked (top right when started from a
 * key bind). Click outside, Esc or q closes it; starting the same panel again toggles it off.
 * Keys: j l Tab next, k h Shift+Tab previous, Enter activates. notif: c clear history, d toggle
 * do-not-disturb. disks: Enter mounts or unmounts, e ejects the whole drive.
 * Colors come from ~/.config/gtk-3.0/gtk.css (written by matugen/desktop-tools.py).
 * DUNST_HISTORY_JSON / DISKS_LSBLK_JSON read saved dumps instead of live data, DISKS_ALLOW_LOOP=1
 * also lists loop devices (both for tests).
 *
 * Build: make -C ~/.config/waybar/dropdown
 */
#include <gtk/gtk.h>
#include <gtk-layer-shell.h>
#include <json-glib/json-glib.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define BAR_BOTTOM 36 /* bar margin 6 + height 26 + a 4px gap */
#define SIDE 6        /* window gap, equals the bar block edge */

static const char *CSS =
    "window.dropdown { background-color: transparent; }"
    ".panel { background-color: alpha(@window_bg_color, 0.96); border: 1px solid @borders; border-radius: 0; }"
    ".panel, .panel * { font-family: 'JetBrainsMono Nerd Font'; font-size: 12px; }"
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
    "button.row:hover, button.row:focus { background-color: @accent_bg_color; }"
    "button.row:hover label, button.row:focus label { color: @accent_fg_color; }"
    "scrolledwindow undershoot, scrolledwindow overshoot { background: none; }"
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
    if (!strcmp(app.kind, "power")) {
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
        gtk_widget_set_size_request(box, app.width, -1);
    }
    if (power) build_power(box);
    else if (!strcmp(app.kind, "notif")) build_notif(box);
    else build_disks(box);
    gtk_container_add(GTK_CONTAINER(app.holder), box);
    gtk_widget_show_all(app.holder);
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
    if (argc != 2 || (strcmp(argv[1], "notif") && strcmp(argv[1], "disks") && strcmp(argv[1], "power"))) {
        fprintf(stderr, "usage: dropdown notif|disks|power\n");
        return 2;
    }
    app.kind = argv[1];
    if (!single_instance(app.kind)) return 0;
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

    app.width = !strcmp(app.kind, "notif") ? 270 : 240;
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
    gtk_main();
    return 0;
}
