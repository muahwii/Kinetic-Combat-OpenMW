import os, re, struct, math

DATA_FILES = r"C:\Steam\steamapps\common\Morrowind\Data Files"

CREATURE_CATALOG = [
    ("Dremora (xdremora.nif)", r"meshes\r\xdremora.nif"),
    ("Skeleton (xskeleton.nif)", r"meshes\r\xskeleton.nif"),
    ("Golden Saint (xgoldensaint.nif)", r"meshes\r\xgoldensaint.nif"),
    ("Flame Atronach (xatronach_flame.nif)", r"meshes\r\xatronach_flame.nif"),
    ("Frost Atronach (xatronach_frost.nif)", r"meshes\r\xatronach_frost.nif"),
    ("Storm Atronach (xatronach_storm.nif)", r"meshes\r\xatronach_storm.nif"),
    ("Clannfear (xclannfear.nif)", r"meshes\r\xclannfear.nif"),
    ("Ogrim (xogrim.nif)", r"meshes\r\xogrim.nif"),
    ("Bonelord (xbonelord.nif)", r"meshes\r\xbonelord.nif"),
    ("Guar (xguar.nif)", r"meshes\r\xguar.nif"),
    ("Alit (xalit.nif)", r"meshes\r\xalit.nif"),
    ("Kagouti (xkagouti.nif)", r"meshes\r\xkagouti.nif"),
    ("Kwama Warrior (xkwama warrior.nif)", r"meshes\r\xkwama warrior.nif"),
    ("Cliff Racer (xcliffracer.nif)", r"meshes\r\xcliffracer.nif"),
]

_bsa_cache = {}

def index_bsa(bsa_path):
    if bsa_path in _bsa_cache: return _bsa_cache[bsa_path]
    idx = {}
    if not os.path.exists(bsa_path):
        _bsa_cache[bsa_path] = idx; return idx
    with open(bsa_path, "rb") as f:
        magic, hash_offset, file_count = struct.unpack("<III", f.read(12))
        if magic != 0x00000100:
            _bsa_cache[bsa_path] = idx; return idx
        size_offsets = [struct.unpack("<II", f.read(8)) for _ in range(file_count)]
        name_offsets = struct.unpack(f"<{file_count}I", f.read(4 * file_count))
        names_blob = f.read(hash_offset - (12 + 12 * file_count))
        data_start = 12 + hash_offset + 8 * file_count
        for i in range(file_count):
            off = name_offsets[i]
            end = names_blob.find(b"\x00", off)
            name = names_blob[off:end].decode("latin1").lower().replace("/", "\\")
            sz, rel_off = size_offsets[i]
            idx[name] = (data_start + rel_off, sz)
    _bsa_cache[bsa_path] = idx
    return idx

def load_nif_bytes(rel_path):
    rel_norm = rel_path.lower().replace("/", "\\")
    loose = os.path.join(DATA_FILES, rel_norm)
    if os.path.exists(loose): return open(loose, "rb").read()
    for bsa_name in ("Morrowind.bsa", "Tribunal.bsa", "Bloodmoon.bsa"):
        bsa_path = os.path.join(DATA_FILES, bsa_name)
        idx = index_bsa(bsa_path)
        if rel_norm in idx:
            offset, size = idx[rel_norm]
            with open(bsa_path, "rb") as f:
                f.seek(offset); return f.read(size)
    return None

def mat4_mul(a, b):
    return [[sum(a[r][k]*b[k][c] for k in range(4)) for c in range(4)] for r in range(4)]

def make_transform(tx, ty, tz, rot9, scale):
    return [
        [rot9[0]*scale, rot9[1]*scale, rot9[2]*scale, tx],
        [rot9[3]*scale, rot9[4]*scale, rot9[5]*scale, ty],
        [rot9[6]*scale, rot9[7]*scale, rot9[8]*scale, tz],
        [0.0, 0.0, 0.0, 1.0],
    ]

def transform_pt(m, x, y, z):
    return (
        m[0][0]*x + m[0][1]*y + m[0][2]*z + m[0][3],
        m[1][0]*x + m[1][1]*y + m[1][2]*z + m[1][3],
        m[2][0]*x + m[2][1]*y + m[2][2]*z + m[2][3],
    )

def parse_av(raw, p):
    nlen = struct.unpack_from("<I", raw, p)[0]; p += 4
    name = raw[p:p+nlen].decode("latin1", errors="ignore"); p += nlen + 8
    flags = struct.unpack_from("<H", raw, p)[0]; p += 2
    tx, ty, tz = struct.unpack_from("<fff", raw, p); p += 12
    rot = struct.unpack_from("<9f", raw, p); p += 36
    scale = struct.unpack_from("<f", raw, p)[0]; p += 4
    n_props = struct.unpack_from("<I", raw, p)[0]; p += 4 + 4 * n_props
    has_bb = raw[p]; p += 1
    if has_bb: p += 60
    return name, flags, make_transform(tx, ty, tz, rot, scale), p
def parse_nif_mesh(rel_path):
    raw = load_nif_bytes(rel_path)
    if not raw: return None
    nl = raw.find(b"\n")
    ordered = []
    for m in re.finditer(b"([\x04-\x28])\x00\x00\x00((?:Ni[A-Za-z]+|RootCollisionNode|AvoidNode))", raw[nl+9:]):
        if m.group(1)[0] == len(m.group(2)):
            ordered.append((nl + 9 + m.start(), m.group(2).decode("latin1"), nl + 9 + m.end()))
    ordered.sort(key=lambda x: x[0])

    nodes, shapes, geom_data, skin_inst, skin_data = {}, {}, {}, {}, {}
    for b_idx, (_, btype, p) in enumerate(ordered):
        try:
            if btype in ("NiNode", "RootCollisionNode", "NiBSAnimationNode", "NiBSParticleNode"):
                nm, fl, lm, p = parse_av(raw, p)
                n_ch = struct.unpack_from("<I", raw, p)[0]; p += 4
                nodes[b_idx] = (nm, fl, lm, list(struct.unpack_from(f"<{n_ch}i", raw, p)))
            elif btype in ("NiTriShape", "NiTriStrips"):
                nm, fl, lm, p = parse_av(raw, p)
                d_ref, sk_ref = struct.unpack_from("<ii", raw, p)
                shapes[b_idx] = (nm, fl, lm, d_ref, sk_ref)
            elif btype in ("NiTriShapeData", "NiTriStripsData"):
                nv = struct.unpack_from("<H", raw, p)[0]; p += 2
                has_v = raw[p]; p += 1
                verts = [struct.unpack_from("<fff", raw, p + 12*k) for k in range(nv)] if has_v else []
                if has_v: p += 12 * nv
                p += (1 + 12 * nv) if raw[p] else 1
                p += 16
                p += (1 + 16 * nv) if raw[p] else 1
                nuv = struct.unpack_from("<H", raw, p)[0]; p += 2
                p += (1 + 8 * nv * (nuv & 0x3F)) if raw[p] else 1
                ntris = struct.unpack_from("<H", raw, p)[0]; p += 2
                if btype == "NiTriShapeData":
                    p += 4
                    tris = [struct.unpack_from("<HHH", raw, p + 6*k) for k in range(ntris)]
                else:
                    n_strips = struct.unpack_from("<H", raw, p)[0]; p += 2
                    s_lens = struct.unpack_from(f"<{n_strips}H", raw, p); p += 2 * n_strips
                    tris = []
                    for sl in s_lens:
                        strip = struct.unpack_from(f"<{sl}H", raw, p); p += 2 * sl
                        for k in range(sl - 2):
                            a, b, c = strip[k], strip[k+1], strip[k+2]
                            if a != b and b != c and a != c:
                                tris.append((a, b, c) if k % 2 == 0 else (a, c, b))
                geom_data[b_idx] = (verts, tris)
            elif btype == "NiSkinInstance":
                sd_ref, r_ref, nb = struct.unpack_from("<iiI", raw, p); p += 12
                skin_inst[b_idx] = (sd_ref, r_ref, list(struct.unpack_from(f"<{nb}i", raw, p)))
            elif btype == "NiSkinData":
                srot = struct.unpack_from("<9f", raw, p); p += 36
                stx, sty, stz = struct.unpack_from("<fff", raw, p); p += 12
                ss = struct.unpack_from("<f", raw, p)[0]; p += 4
                sm = make_transform(stx, sty, stz, srot, ss)
                nb, nv = struct.unpack_from("<II", raw, p); p += 8
                entries = []
                for _ in range(nb):
                    brot = struct.unpack_from("<9f", raw, p); p += 36
                    btx, bty, btz = struct.unpack_from("<fff", raw, p); p += 12
                    bs = struct.unpack_from("<f", raw, p)[0]; p += 20
                    nw = struct.unpack_from("<H", raw, p)[0]; p += 2
                    vw = [struct.unpack_from("<Hf", raw, p + 6*k) for k in range(nw)]; p += 6 * nw
                    entries.append((make_transform(btx, bty, btz, brot, bs), vw))
                skin_data[b_idx] = (sm, entries)
        except Exception:
            pass

    ident = [[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]
    world_mats, hidden = {}, set()
    def walk(idx, pm, hid):
        if idx not in nodes: return
        nm, fl, lm, ch = nodes[idx]
        ish = hid or (fl & 1) != 0 or "shadow" in nm.lower() or "collision" in nm.lower()
        wm = mat4_mul(pm, lm)
        world_mats[idx] = wm
        if ish: hidden.add(idx)
        for c in ch:
            if c in nodes: walk(c, wm, ish)
            elif c in shapes:
                world_mats[c] = mat4_mul(wm, shapes[c][2])
                if ish: hidden.add(c)
    if nodes: walk(min(nodes.keys()), ident, False)

    all_verts, all_tris = [], []
    for s_idx, (nm, fl, lm, d_ref, sk_ref) in shapes.items():
        if s_idx in hidden or (fl & 1) != 0 or "shadow" in nm.lower() or d_ref not in geom_data: continue
        verts, tris = geom_data[d_ref]
        base = len(all_verts) // 3
        if sk_ref in skin_inst and skin_inst[sk_ref][0] in skin_data:
            sd_ref, _, bone_refs = skin_inst[sk_ref]
            sm, entries = skin_data[sd_ref]
            bmats = [mat4_mul(sm, mat4_mul(world_mats.get(bone_refs[i], ident), entries[i][0])) if i < len(entries) else ident for i in range(len(bone_refs))]
            acc = [[0.0, 0.0, 0.0] for _ in range(len(verts))]
            ws = [0.0] * len(verts)
            for bi, (_, vw) in enumerate(entries):
                m = bmats[bi]
                for vi, w in vw:
                    if vi < len(verts):
                        tx, ty, tz = transform_pt(m, *verts[vi])
                        acc[vi][0] += tx*w; acc[vi][1] += ty*w; acc[vi][2] += tz*w; ws[vi] += w
            for vi, v in enumerate(verts):
                wx, wy, wz = acc[vi] if ws[vi] > 0.001 else transform_pt(world_mats.get(s_idx, lm), *v)
                all_verts.extend([round(wx, 3), round(wz, 3), round(wy, 3)])
        else:
            wm = world_mats.get(s_idx, lm)
            for v in verts:
                wx, wy, wz = transform_pt(wm, *v)
                all_verts.extend([round(wx, 3), round(wz, 3), round(wy, 3)])
        for a, b, c in tris:
            if a < len(verts) and b < len(verts) and c < len(verts):
                all_tris.extend([base + a, base + b, base + c])

    if not all_verts: return None
    xs, ys, zs = all_verts[0::3], all_verts[1::3], all_verts[2::3]
    miny = min(ys)
    if miny != 0:
        for i in range(1, len(all_verts), 3): all_verts[i] = round(all_verts[i] - miny, 3)
        ys = all_verts[1::3]
    return {"verts": all_verts, "tris": all_tris, "bounds": {"minX": min(xs), "maxX": max(xs), "minY": min(ys), "maxY": max(ys), "minZ": min(zs), "maxZ": max(zs)}}