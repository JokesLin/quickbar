#!/usr/bin/python3
# -*- coding: utf-8 -*-
"""划词翻译服务：必应在线翻译（缓存令牌）+ 苹果本机翻译兜底，结果复制到剪贴板并弹窗显示。"""
import sys
import os
import re
import json
import time
import tempfile
import subprocess
import urllib.request
import urllib.parse
import http.cookiejar

UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
CACHE_FILE = os.path.join(tempfile.gettempdir(), 'selection_translate_bing_token_%d.json' % os.getuid())


def read_stdin():
    data = sys.stdin.buffer.read()
    text = data.decode('utf-8', errors='replace').strip()
    return text


def choose_target(text):
    # 中文字符较多则译为英文，否则译为简体中文
    cjk = sum(1 for ch in text if '\u4e00' <= ch <= '\u9fff')
    letters = sum(1 for ch in text if ch.isalpha())
    if cjk > 0 and cjk * 3 >= max(letters, 1):
        return 'en'
    return 'zh-Hans'


BING_MAX_CHUNK_CHARS = 900


def split_chunks(text, max_chars=BING_MAX_CHUNK_CHARS):
    """Split long text into <= max_chars chunks along paragraph / sentence boundaries."""
    if len(text) <= max_chars:
        return [text]
    chunks = []
    current = ''

    def flush():
        nonlocal current
        if current:
            chunks.append(current)
            current = ''

    for para in text.split('\n'):
        piece = (para + '\n') if para else '\n'
        if len(current) + len(piece) <= max_chars:
            current += piece
            continue
        flush()
        if len(piece) <= max_chars:
            current = piece
            continue
        # Split long single paragraph on sentence boundaries
        parts = re.split(r'(?<=[。！？.!?;；])\s*', piece)
        for seg in parts:
            if not seg:
                continue
            if len(current) + len(seg) <= max_chars:
                current += seg
            elif len(seg) <= max_chars:
                flush()
                current = seg
            else:
                flush()
                for idx in range(0, len(seg), max_chars):
                    chunks.append(seg[idx:idx + max_chars])
    flush()
    if chunks and not text.endswith('\n') and chunks[-1].endswith('\n'):
        chunks[-1] = chunks[-1][:-1]
    return [c for c in chunks if c]


def _write_cache_file(tok_info):
    try:
        fd = os.open(CACHE_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            json.dump(tok_info, f)
    except Exception:
        pass


def parse_bing_token(html):
    m = re.search(r'\[(\d{10,})\s*,\s*"([A-Za-z0-9_-]{16,})"\s*,\s*3600000\]', html)
    ig_m = re.search(r'IG:"([^"]+)"', html)
    if not m or not ig_m:
        raise RuntimeError('必应翻译页面结构变化或触发风控，无法解析令牌')
    iid_m = re.search(r'IID:"([^"]+)"', html) or re.search(r'data-iid="([^"]+)"', html)
    iid = iid_m.group(1) if iid_m else 'translator.5023'
    return {'key': m.group(1), 'token': m.group(2), 'ig': ig_m.group(1), 'iid': iid, 'ts': time.time()}


def bing_translate_once(text, to_lang):
    cj = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
    opener.addheaders = [('User-Agent', UA), ('Accept-Language', 'zh-CN,zh;q=0.9')]

    cached = None
    try:
        if os.path.exists(CACHE_FILE):
            with open(CACHE_FILE, 'r', encoding='utf-8') as f:
                c = json.load(f)
            if time.time() - c.get('ts', 0) < 2400:
                cached = c
    except Exception:
        cached = None

    def post_chunk(tok_info, chunk_text):
        data = urllib.parse.urlencode({
            'fromLang': 'auto-detect',
            'text': chunk_text,
            'to': to_lang,
            'token': tok_info['token'],
            'key': tok_info['key'],
            'tryFetchingGenderDebiasedTranslations': 'true'
        }).encode('utf-8')
        url = 'https://cn.bing.com/ttranslatev3?isVertical=1&&IG=%s&IID=%s' % (tok_info['ig'], tok_info['iid'])
        req = urllib.request.Request(url, data=data, headers={
            'Content-Type': 'application/x-www-form-urlencoded',
            'Referer': 'https://cn.bing.com/translator'
        })
        with opener.open(req, timeout=10) as r:
            j = json.loads(r.read().decode('utf-8'))
        if not isinstance(j, list) or not j or 'translations' not in j[0]:
            raise RuntimeError('必应返回异常响应')
        return j[0]['translations'][0]['text'], j[0].get('detectedLanguage', {}).get('language', '')

    def post_translate(tok_info):
        chunks = split_chunks(text)
        outputs = []
        detected = ''
        for ch in chunks:
            t_out, lang = post_chunk(tok_info, ch)
            outputs.append(t_out)
            if not detected and lang:
                detected = lang
        return ''.join(outputs), detected

    if cached:
        try:
            return post_translate(cached)
        except Exception:
            pass

    html = opener.open('https://cn.bing.com/translator', timeout=10).read().decode('utf-8', errors='ignore')
    tok_info = parse_bing_token(html)
    _write_cache_file(tok_info)
    return post_translate(tok_info)


def apple_fallback(text, to_lang):
    bin_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'translator_apple')
    if not os.path.exists(bin_path):
        raise RuntimeError('本机离线翻译组件不存在')
    target = 'zh-Hans' if to_lang.startswith('zh') else 'en'
    p = subprocess.run([bin_path, target], input=text.encode('utf-8'), capture_output=True, timeout=60)
    out = p.stdout.decode('utf-8', errors='replace')
    for line in out.splitlines():
        if line.startswith('RESULT:'):
            return line[len('RESULT:'):]
    raise RuntimeError('本机翻译不可用（可能未下载离线语言包）')


def copy_clipboard(text):
    p = subprocess.Popen(['/usr/bin/pbcopy'], stdin=subprocess.PIPE)
    p.communicate(text.encode('utf-8'))


def show_dialog(title, message, text=''):
    args = ['/usr/bin/osascript',
            '-e', 'on run argv',
            '-e', 'set ttl to item 1 of argv',
            '-e', 'set msg to item 2 of argv',
            '-e', 'if (count of argv) > 2 then',
            '-e', 'display dialog msg default answer (item 3 of argv) buttons {"关闭"} default button "关闭" with title ttl giving up after 30',
            '-e', 'else',
            '-e', 'display dialog msg buttons {"关闭"} default button "关闭" with title ttl giving up after 30',
            '-e', 'end if',
            '-e', 'end run',
            '--', title, message]
    if text:
        args.append(text)
    subprocess.run(args, capture_output=True, timeout=60)


def main():
    raw_args = sys.argv[1:]
    args = []
    engine_pref = 'auto'
    i = 0
    while i < len(raw_args):
        a = raw_args[i]
        if a == '--engine' and i + 1 < len(raw_args):
            engine_pref = raw_args[i + 1].strip().lower()
            i += 2
            continue
        if a.startswith('--engine='):
            engine_pref = a.split('=', 1)[1].strip().lower()
            i += 1
            continue
        if not a.startswith('--'):
            args.append(a)
        i += 1

    json_mode = '--json' in raw_args
    no_dialog = '--no-dialog' in raw_args or json_mode
    no_clipboard = '--no-clipboard' in raw_args or json_mode

    text = read_stdin()
    if not text:
        if json_mode:
            print(json.dumps({'ok': False, 'error': '没有收到选中的文字'}, ensure_ascii=False))
        elif not no_dialog:
            show_dialog('划词翻译', '没有收到选中的文字。请先选中一段可复制的文本再试。')
        sys.exit(2)

    to_lang = args[0] if args else choose_target(text)
    to_lang_norm = 'zh-Hans' if to_lang.lower().startswith('zh') else 'en'
    err_msg = ''
    result = None
    source_info = ''
    used_engine = ''

    if engine_pref == 'apple':
        try:
            result = apple_fallback(text, to_lang_norm)
            source_info = '本机离线'
            used_engine = 'apple'
        except Exception as e2:
            if json_mode:
                print(json.dumps({'ok': False, 'error': '本机离线翻译不可用：%s' % str(e2)[:160]}, ensure_ascii=False))
            elif not no_dialog:
                show_dialog('划词翻译失败', '本机翻译不可用：%s' % str(e2)[:160])
            sys.exit(1)
    else:
        try:
            result, detected = bing_translate_once(text, to_lang_norm)
            source_info = detected or ''
            used_engine = 'bing'
        except Exception as e:
            err_msg = str(e)
            if engine_pref == 'bing':
                if json_mode:
                    print(json.dumps({'ok': False, 'error': '必应在线翻译不可用：%s' % err_msg[:160]}, ensure_ascii=False))
                elif not no_dialog:
                    show_dialog('划词翻译失败', '在线翻译不可用：%s' % err_msg[:160])
                sys.exit(1)
            try:
                result = apple_fallback(text, to_lang_norm)
                source_info = '本机离线'
                used_engine = 'apple'
            except Exception as e2:
                if json_mode:
                    print(json.dumps({
                        'ok': False,
                        'error': '在线翻译不可用：%s；本机翻译也不可用：%s' % (err_msg[:120], str(e2)[:120])
                    }, ensure_ascii=False))
                elif not no_dialog:
                    show_dialog('划词翻译失败', '在线翻译不可用：%s\n本机翻译也不可用：%s' % (err_msg[:120], str(e2)[:120]))
                sys.exit(1)

    if not no_clipboard:
        copy_clipboard(result)
    if json_mode:
        print(json.dumps({
            'ok': True,
            'text': result,
            'engine': used_engine,
            'target': to_lang_norm,
            'detected': source_info,
        }, ensure_ascii=False))
        return
    if not no_dialog:
        label = '（英→中）' if to_lang_norm.startswith('zh') else '（中→英）'
        show_dialog('划词翻译 ' + label, '译文已自动复制到剪贴板，可直接 ⌘V 粘贴：', result)
    print(result)


if __name__ == '__main__':
    main()
