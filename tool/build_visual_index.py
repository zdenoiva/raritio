"""Builds the visual card index for Raritio (P3 fallback).

It embeds TCGdex card images (English catalogue) with DINOv2-small (ONNX,
quantized) and writes a compact int8 index the app downloads at runtime.

Usage:
  python tool/build_visual_index.py --model path/to/dinov2-small-quant.onnx \
      --cache path/to/cache --out docs/visual

The script checkpoints each worker, so it can be resumed after interruption.
"""

import argparse
import hashlib
import json
import multiprocessing as mp
import os
import threading
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import requests
from PIL import Image

CARDS_API = 'https://api.tcgdex.net/v2/en/cards'
MANIFEST_INDEX_URL = 'https://zdenoiva.github.io/raritio/visual/index.bin'
MANIFEST_MODEL_URL = 'https://zdenoiva.github.io/raritio/visual/dinov2-small.onnx'
MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)[:, None, None]
STD = np.array([0.229, 0.224, 0.225], dtype=np.float32)[:, None, None]
SIZE = 224
DIM = 384
BATCH = 16


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def safe_name(card_id):
    return ''.join(c if (c.isalnum() or c in '.-_') else '_' for c in card_id)


def fetch_cards():
    r = requests.get(CARDS_API, timeout=120)
    r.raise_for_status()
    cards = [c for c in r.json() if c.get('image')]
    return cards


def download_images(cards, cache_dir, workers):
    os.makedirs(cache_dir, exist_ok=True)
    local = threading.local()

    def session():
        s = getattr(local, 's', None)
        if s is None:
            s = requests.Session()
            local.s = s
        return s

    def fetch(item):
        idx, card = item
        path = os.path.join(cache_dir, f'{idx:05d}_{safe_name(card["id"])}.webp')
        if os.path.exists(path) and os.path.getsize(path) > 500:
            try:
                Image.open(path).verify()
                return idx, path
            except Exception:
                pass
        for _ in range(3):
            try:
                r = session().get(card['image'] + '/low.webp', timeout=25)
                if r.status_code == 200 and r.content[:4] == b'RIFF':
                    with open(path, 'wb') as f:
                        f.write(r.content)
                    return idx, path
            except Exception:
                pass
            time.sleep(0.5)
        return idx, None

    t0 = time.time()
    done = 0
    valid = {}
    with ThreadPoolExecutor(max_workers=workers) as ex:
        for idx, path in ex.map(fetch, enumerate(cards), chunksize=16):
            done += 1
            if path:
                valid[idx] = path
            if done % 2000 == 0:
                print(f'download {done}/{len(cards)} ok={len(valid)} {time.time() - t0:.0f}s', flush=True)
    print(f'download done ok={len(valid)} in {time.time() - t0:.0f}s', flush=True)
    return valid


def load_input(path):
    im = Image.open(path).convert('RGB').resize((SIZE, SIZE), Image.BICUBIC)
    x = np.asarray(im, dtype=np.float32).transpose(2, 0, 1) / 255.0
    return (x - MEAN) / STD


def worker(rank, model_path, items, part_path):
    import onnxruntime as ort

    start = 0
    ids = []
    embs = None
    if os.path.exists(part_path):
        try:
            z = np.load(part_path, allow_pickle=False)
            ids = list(z['ids'])
            embs = z['emb'].astype(np.float16)
            start = len(ids)
            print(f'worker {rank}: resume at {start}', flush=True)
        except Exception:
            start = 0
            ids = []
            embs = None

    if start >= len(items):
        print(f'worker {rank}: already done', flush=True)
        return

    so = ort.SessionOptions()
    so.intra_op_num_threads = 4
    so.inter_op_num_threads = 1
    sess = ort.InferenceSession(model_path, sess_options=so, providers=['CPUExecutionProvider'])
    input_name = sess.get_inputs()[0].name

    if embs is None:
        embs = np.zeros((0, DIM), dtype=np.float16)
    pending_ids = []
    pending_x = []
    t0 = time.time()
    done = start
    new_parts = []
    for idx, path in items[start:]:
        try:
            pending_x.append(load_input(path))
        except Exception:
            # keep alignment: use a zero vector for unreadable images
            pending_x.append(np.zeros((3, SIZE, SIZE), dtype=np.float32))
        pending_ids.append(idx)
        if len(pending_x) >= BATCH:
            out = sess.run(None, {input_name: np.stack(pending_x)})[0][:, 0, :]
            norms = np.linalg.norm(out, axis=1, keepdims=True) + 1e-8
            new_parts.append((out / norms).astype(np.float16))
            ids.extend(pending_ids)
            pending_ids = []
            pending_x = []
            if len(ids) % 400 == 0:
                allnew = np.concatenate(new_parts, axis=0)
                embs = np.concatenate([embs, allnew], axis=0)
                np.savez(part_path, ids=np.array(ids), emb=embs)
                print(f'worker {rank}: {len(ids)}/{len(items)} {time.time() - t0:.0f}s', flush=True)
                new_parts = []

    if pending_x:
        out = sess.run(None, {input_name: np.stack(pending_x)})[0][:, 0, :]
        norms = np.linalg.norm(out, axis=1, keepdims=True) + 1e-8
        new_parts.append((out / norms).astype(np.float16))
        ids.extend(pending_ids)
    if new_parts:
        embs = np.concatenate([embs] + new_parts, axis=0)
    np.savez(part_path, ids=np.array(ids), emb=embs)
    print(f'worker {rank}: done {len(ids)} in {time.time() - t0:.0f}s', flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--model', required=True)
    ap.add_argument('--cache', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--workers', type=int, default=24)
    ap.add_argument('--procs', type=int, default=3)
    ap.add_argument('--limit', type=int, default=0)
    args = ap.parse_args()

    cards = fetch_cards()
    if args.limit:
        cards = cards[:args.limit]
    print('cards with image', len(cards), flush=True)
    valid = download_images(cards, args.cache, args.workers)

    items = sorted(valid.items())
    parts_dir = os.path.join(args.cache, 'parts')
    os.makedirs(parts_dir, exist_ok=True)
    procs = []
    for rank in range(args.procs):
        part_items = items[rank::args.procs]
        part_path = os.path.join(parts_dir, f'part_{rank}.npz')
        p = mp.Process(target=worker, args=(rank, args.model, part_items, part_path))
        p.start()
        procs.append(p)
    for p in procs:
        p.join()

    # Merge parts
    all_ids = {}
    all_emb = {}
    for rank in range(args.procs):
        z = np.load(os.path.join(parts_dir, f'part_{rank}.npz'), allow_pickle=False)
        for cid, e in zip(z['ids'].tolist(), z['emb']):
            all_ids[int(cid)] = cards[int(cid)]['id']
            all_emb[int(cid)] = e
    keys = sorted(all_ids)
    print('embedded', len(keys), flush=True)

    os.makedirs(args.out, exist_ok=True)
    out_path = os.path.join(args.out, 'index.bin')
    with open(out_path, 'wb') as f:
        f.write(b'RVIX')
        f.write(np.uint32(1).tobytes())
        f.write(np.uint32(DIM).tobytes())
        f.write(np.uint32(len(keys)).tobytes())
        for k in keys:
            cid = all_ids[k].encode('utf-8')
            f.write(np.uint16(len(cid)).tobytes())
            f.write(cid)
            v = all_emb[k].astype(np.float32)
            m = float(np.max(np.abs(v))) or 1.0
            q = np.clip(np.round(v / m * 127.0), -127, 127).astype(np.int8)
            f.write(q.tobytes())
            f.write(np.float32(m / 127.0).tobytes())

    model_dest = os.path.join(args.out, 'dinov2-small.onnx')
    if os.path.abspath(args.model) != os.path.abspath(model_dest):
        with open(args.model, 'rb') as src, open(model_dest, 'wb') as dst:
            while True:
                chunk = src.read(1 << 20)
                if not chunk:
                    break
                dst.write(chunk)

    manifest = {
        'format': 'raritio-visual-index',
        'version': 1,
        'model': 'dinov2-small-quant',
        'dim': DIM,
        'count': len(keys),
        'index': {
            'url': MANIFEST_INDEX_URL,
            'size': os.path.getsize(out_path),
            'sha256': sha256_file(out_path),
        },
        'modelFile': {
            'url': MANIFEST_MODEL_URL,
            'size': os.path.getsize(model_dest),
            'sha256': sha256_file(model_dest),
        },
    }
    with open(os.path.join(args.out, 'manifest.json'), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, indent=2)
    print('wrote', out_path, manifest['index']['size'], 'bytes, count', len(keys), flush=True)


if __name__ == '__main__':
    main()
