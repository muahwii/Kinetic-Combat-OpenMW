#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <ctype.h>
#include <math.h>
#include <windows.h>

#pragma pack(push, 1)
typedef struct {
    float weight;
    int32_t value;
    int16_t type;
    int16_t health;
    float speed;
    float reach;
    int16_t enchantPts;
    uint8_t chopMin, chopMax;
    uint8_t slashMin, slashMax;
    uint8_t thrustMin, thrustMax;
    int32_t flags;
} TES3_WPDT;
#pragma pack(pop)

typedef struct {
    char id[128];
    char model[128];
    int16_t type;
    float weight;
    float speed;
    float reach;
    uint8_t chopMax, slashMax, thrustMax;
} WeaponEntry;

static WeaponEntry *g_weapons = NULL;
static size_t g_count = 0, g_cap = 0;

static void to_lower_copy(char *dst, const char *src, size_t maxLen) {
    size_t i = 0;
    for (; i + 1 < maxLen && src[i]; i++) dst[i] = (char)tolower((unsigned char)src[i]);
    dst[i] = '\0';
}

static void upsert_weapon(const WeaponEntry *w) {
    if (!w->id[0] || w->type < 0 || w->type > 13) return;
    for (size_t i = 0; i < g_count; i++) {
        if (strcmp(g_weapons[i].id, w->id) == 0) {
            g_weapons[i] = *w;
            return;
        }
    }
    if (g_count == g_cap) {
        g_cap = g_cap ? g_cap * 2 : 1024;
        g_weapons = (WeaponEntry *)realloc(g_weapons, g_cap * sizeof(WeaponEntry));
    }
    g_weapons[g_count++] = *w;
}

static void parse_tes3_plugin(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return;
    char tag[5] = {0};
    uint32_t recSize = 0, hdrFlags = 0, recFlags = 0;
    while (fread(tag, 1, 4, f) == 4) {
        if (fread(&recSize, 4, 1, f) != 1) break;
        if (fread(&hdrFlags, 4, 1, f) != 1) break;
        if (fread(&recFlags, 4, 1, f) != 1) break;
        long recEnd = ftell(f) + (long)recSize;
        if (strcmp(tag, "WEAP") == 0 && recSize < 65536) {
            WeaponEntry w;
            memset(&w, 0, sizeof(w));
            w.type = -1; w.reach = 1.0f; w.speed = 1.0f;
            while (ftell(f) + 8 <= recEnd) {
                char sub[5] = {0};
                uint32_t subSize = 0;
                if (fread(sub, 1, 4, f) != 4) break;
                if (fread(&subSize, 4, 1, f) != 1) break;
                long subEnd = ftell(f) + (long)subSize;
                if (subEnd > recEnd) break;
                if (strcmp(sub, "NAME") == 0 && subSize > 0) {
                    char buf[256] = {0};
                    size_t n = subSize < 255 ? subSize : 255;
                    fread(buf, 1, n, f); buf[n] = '\0';
                    to_lower_copy(w.id, buf, sizeof(w.id));
                } else if (strcmp(sub, "MODL") == 0 && subSize > 0) {
                    char buf[256] = {0};
                    size_t n = subSize < 255 ? subSize : 255;
                    fread(buf, 1, n, f); buf[n] = '\0';
                    to_lower_copy(w.model, buf, sizeof(w.model));
                } else if (strcmp(sub, "WPDT") == 0 && subSize >= sizeof(TES3_WPDT)) {
                    TES3_WPDT wp;
                    if (fread(&wp, sizeof(TES3_WPDT), 1, f) == 1) {
                        w.weight = wp.weight; w.type = wp.type;
                        w.speed = wp.speed > 0.05f ? wp.speed : 1.0f;
                        w.reach = wp.reach > 0.1f ? wp.reach : 1.0f;
                        w.chopMax = wp.chopMax; w.slashMax = wp.slashMax; w.thrustMax = wp.thrustMax;
                    }
                }
                fseek(f, subEnd, SEEK_SET);
            }
            upsert_weapon(&w);
        }
        fseek(f, recEnd, SEEK_SET);
    }
    fclose(f);
}
static void scan_dir_plugins(const char *dir) {
    char pattern[MAX_PATH];
    snprintf(pattern, sizeof(pattern), "%s\\*", dir);
    WIN32_FIND_DATAA fd;
    HANDLE h = FindFirstFileA(pattern, &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        if (strcmp(fd.cFileName, ".") == 0 || strcmp(fd.cFileName, "..") == 0) continue;
        char full[MAX_PATH];
        snprintf(full, sizeof(full), "%s\\%s", dir, fd.cFileName);
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            scan_dir_plugins(full);
        } else {
            char low[MAX_PATH];
            to_lower_copy(low, fd.cFileName, sizeof(low));
            size_t len = strlen(low);
            if ((len > 4 && strcmp(low + len - 4, ".esm") == 0) ||
                (len > 4 && strcmp(low + len - 4, ".esp") == 0) ||
                (len > 9 && strcmp(low + len - 9, ".omwaddon") == 0)) {
                parse_tes3_plugin(full);
            }
        }
    } while (FindNextFileA(h, &fd));
    FindClose(h);
}

static void write_lua_escaped(FILE *out, const char *s) {
    fputc('"', out);
    for (; *s; s++) {
        if (*s == '"' || *s == '\\') fputc('\\', out);
        fputc(*s, out);
    }
    fputc('"', out);
}

static void emit_lua(const char *outPath) {
    FILE *out = fopen(outPath, "wb");
    if (!out) { fprintf(stderr, "Failed to open output: %s\n", outPath); exit(1); }
    fprintf(out, "-- Auto-generated by pm-hitboxgen.exe (%zu weapon records)\nreturn {\n", g_count);
    for (size_t i = 0; i < g_count; i++) {
        const WeaponEntry *w = &g_weapons[i];
        int isRanged = (w->type == 9 || w->type == 10 || w->type == 11);
        int isAmmo   = (w->type == 12 || w->type == 13);
        if (isAmmo) continue;

        float reachUnits = 128.0f * w->reach + 28.0f;
        float hiltMax = 0.26f, tipMin = 0.74f, coneCos = 0.88f, projRadius = 10.0f;
        float hiltDmg = 0.52f, midDmg = 1.00f, tipDmg = 1.20f, tipPen = 0.16f;
        int hiltFat = 18, midFat = 4, tipFat = 10, hiltPoise = 20;
        float hiltPush = 30.0f;

        int isThrustDominant = (w->thrustMax > w->slashMax + 3 && w->thrustMax > w->chopMax + 3);
        int hasRapier = (strstr(w->id, "rapier") || strstr(w->id, "estoc") || strstr(w->id, "foil") || strstr(w->model, "rapier"));
        int hasKatana = (strstr(w->id, "katana") || strstr(w->id, "wakizashi") || strstr(w->id, "dai-katana") || strstr(w->id, "daikatana"));
        int hasStar   = (strstr(w->id, "star") || strstr(w->model, "star"));
        int hasDart   = (strstr(w->id, "dart") || strstr(w->model, "dart"));

        if (isRanged) {
            if (w->type == 9) { projRadius = 10.0f; }
            else if (w->type == 10) { projRadius = 9.0f; }
            else { projRadius = hasStar ? 15.0f : (hasDart ? 8.5f : 11.5f); }
            fprintf(out, "    ["); write_lua_escaped(out, w->id);
            fprintf(out, "] = { isRanged = true, projRadius = %.1f },\n", projRadius);
            continue;
        }

        switch (w->type) {
            case 0: hiltMax = 0.22f; tipMin = 0.78f; coneCos = 0.92f; hiltDmg = 0.55f; midDmg = 1.02f; tipDmg = 1.24f; tipPen = 0.22f; hiltFat = 14; midFat = 2; tipFat = 8; hiltPush = 24.0f; hiltPoise = 16; break;
            case 1: hiltMax = hasRapier ? 0.20f : 0.26f; tipMin = hasRapier ? 0.72f : (hasKatana ? 0.68f : 0.74f); coneCos = (hasRapier || isThrustDominant) ? 0.94f : 0.88f; hiltDmg = 0.52f; midDmg = 1.00f; tipDmg = hasKatana ? 1.24f : 1.20f; tipPen = hasRapier ? 0.26f : 0.16f; hiltFat = 18; midFat = 4; tipFat = 10; hiltPush = 30.0f; hiltPoise = 20; break;
            case 2: hiltMax = 0.28f; tipMin = hasKatana ? 0.66f : 0.70f; coneCos = 0.84f; hiltDmg = 0.50f; midDmg = 0.96f; tipDmg = 1.22f; tipPen = 0.18f; hiltFat = 24; midFat = 6; tipFat = 12; hiltPush = 40.0f; hiltPoise = 28; break;
            case 3: hiltMax = 0.30f; tipMin = 0.72f; coneCos = 0.88f; hiltDmg = 0.52f; midDmg = 0.76f; tipDmg = 1.24f; tipPen = 0.28f; hiltFat = 20; midFat = 12; tipFat = 16; hiltPush = 32.0f; hiltPoise = 24; break;
            case 4: hiltMax = 0.35f; tipMin = 0.70f; coneCos = 0.85f; hiltDmg = 0.50f; midDmg = 0.65f; tipDmg = 1.28f; tipPen = 0.35f; hiltFat = 26; midFat = 16; tipFat = 20; hiltPush = 44.0f; hiltPoise = 32; break;
            case 5: hiltMax = 0.25f; tipMin = 0.75f; coneCos = 0.86f; hiltDmg = 0.55f; midDmg = 0.96f; tipDmg = 1.16f; tipPen = 0.12f; hiltFat = 22; midFat = 16; tipFat = 24; hiltPush = 38.0f; hiltPoise = 26; break;
            case 6: hiltMax = 0.32f; tipMin = 0.78f; coneCos = 0.95f; hiltDmg = 0.50f; midDmg = 0.60f; tipDmg = 1.30f; tipPen = 0.25f; hiltFat = 22; midFat = 14; tipFat = 14; hiltPush = 40.0f; hiltPoise = 28; break;
            case 7: hiltMax = 0.32f; tipMin = 0.74f; coneCos = 0.88f; hiltDmg = 0.50f; midDmg = 0.74f; tipDmg = 1.26f; tipPen = 0.24f; hiltFat = 18; midFat = 10; tipFat = 12; hiltPush = 30.0f; hiltPoise = 22; break;
            case 8: hiltMax = 0.35f; tipMin = 0.72f; coneCos = 0.84f; hiltDmg = 0.50f; midDmg = 0.68f; tipDmg = 1.28f; tipPen = 0.30f; hiltFat = 24; midFat = 14; tipFat = 14; hiltPush = 42.0f; hiltPoise = 30; break;
            default: break;
        }

        float balance = w->weight / (w->reach > 0.2f ? w->reach : 1.0f);
        if (balance > 24.0f) { hiltMax += 0.03f; tipMin -= 0.02f; }
        else if (balance < 8.0f) { hiltMax -= 0.02f; }

        fprintf(out, "    ["); write_lua_escaped(out, w->id);
        fprintf(out, "] = { reachUnits = %.1f, coneCos = %.2f, hiltMax = %.2f, tipMin = %.2f, hiltDmg = %.2f, hiltFatigue = %d, hiltPush = %.1f, hiltPoise = %d, midDmg = %.2f, midFatigue = %d, midPen = 0.00, tipDmg = %.2f, tipFatigue = %d, tipPen = %.2f },\n",
            reachUnits, coneCos, hiltMax, tipMin, hiltDmg, hiltFat, hiltPush, hiltPoise, midDmg, midFat, tipDmg, tipFat, tipPen);
    }
    fprintf(out, "}\n");
    fclose(out);
}

int main(int argc, char **argv) {
    const char *scanRoot = (argc > 1) ? argv[1] : "C:\\Modlists\\LP\\mods";
    const char *outFile  = (argc > 2) ? argv[2] : "scripts\\weaponcleave\\weapon_hitboxes_generated.lua";
    printf("Scanning plugins under: %s\n", scanRoot);
    scan_dir_plugins(scanRoot);
    if (argc > 3) scan_dir_plugins(argv[3]);
    printf("Parsed %zu unique weapon records.\n", g_count);
    emit_lua(outFile);
    printf("Generated optimized Lua hitbox table: %s\n", outFile);
    return 0;
}
