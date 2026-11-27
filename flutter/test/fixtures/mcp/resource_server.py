"""Local MCP resource catalog, including shared names and multi-part responses."""
import json
import sys
import time
from pathlib import Path

mode, journal = sys.argv[1:]
modern = mode != 'legacy'
caps = {'resources': {'listChanged': True}, 'tools': {}}
uri = 'https://example.invalid/notes?leaf=a%2Fb'
cases = ['binary', 'declared', 'large', 'wire', 'changed', 'gone', 'conflict', 'input']
bindings = 'urn:book:'
ready = False


def write(packet):
    print(json.dumps({'jsonrpc': '2.0', **packet}, ensure_ascii=False), flush=True)


for line in sys.stdin:
    request = json.loads(line)
    method, params = request['method'], request.get('params', {})
    with Path(journal).open('a') as out:
        out.write(json.dumps(request) + '\n')
    if method == 'server/discover':
        if not modern:
            write({'id': request['id'], 'error': {'code': -32601, 'message': 'Unknown method'}})
            continue
        ready = True
        result = {'supportedVersions': ['2026-07-28'], 'capabilities': caps}
    elif method == 'initialize':
        result = {'protocolVersion': '2025-11-25', 'serverInfo': {'name': 'book', 'version': '1'}, 'capabilities': caps}
    elif method == 'notifications/initialized':
        ready = True
        continue
    elif ready and method == 'tools/list':
        result = {'tools': []}
    elif ready and method == 'tools/call':
        # An ordinary concurrent tool keeps its original response budget.
        time.sleep(.05)
        result = {'content': [{'type': 'text', 'text': 'z' * (1024 * 1024 + 16)}]}
    elif ready and method == 'resources/list':
        if 'cursor' not in params:
            result = {'resources': [{'name': 'leaf', 'title': '正文', 'uri': uri}], 'nextCursor': 'next/2'}
        else:
            assert params['cursor'] == 'next/2'
            rows = [{'name': 'leaf', 'uri': bindings + k} for k in cases]
            rows[1]['size'] = 65537
            result = {'resources': rows}
    elif ready and method == 'resources/read':
        selected = params['uri']
        block = {'uri': selected}
        if selected == uri:
            result = {'contents': [{**block, 'text': ' 原文\r\n'},
                                   {'uri': bindings + 'mark', 'mimeType': 'image/png', 'blob': 'AAE='},
                                   {'uri': bindings + 'end', 'text': '末页'}]}
        elif selected == bindings + 'binary':
            result = {'contents': [{**block, 'blob': 'AAE='}]}
        elif selected in [bindings + 'large', bindings + 'wire']:
            amount = 21846 if selected.endswith('large') else 600000
            result = {'contents': [{**block, 'text': '册' * amount}]}
        elif selected == bindings + 'changed':
            write({'method': 'notifications/resources/list_changed'})
            result = {'contents': [{**block, 'text': '旧内容'}]}
        elif selected == bindings + 'gone':
            write({'id': request['id'], 'error': {'code': -32002, 'message': '此资源已移除'}})
            continue
        elif selected == bindings + 'input':
            write({'id': request['id'], 'result': {'resultType': 'input_required', 'inputRequests': {}}})
            continue
        elif selected == bindings + 'conflict':
            result = {'contents': [{**block, 'text': 'mixed', 'blob': 'AAE='}]}
        else:
            raise RuntimeError('unlisted URI or preflighted oversized resource')
    else:
        write({'id': request.get('id'), 'error': {'code': -32601, 'message': 'Unknown method'}})
        continue
    if modern:
        assert params['_meta']['io.modelcontextprotocol/protocolVersion'] == '2026-07-28'
        result['resultType'] = 'complete'
    write({'id': request['id'], 'result': result})
