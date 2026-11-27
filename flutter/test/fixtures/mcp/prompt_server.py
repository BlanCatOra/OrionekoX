"""A local stdio MCP prompt server with a paginated catalog."""
import json
import sys
from pathlib import Path

mode, journal = sys.argv[1:]
version = '2026-07-28' if mode == 'modern' else '2025-11-25'
caps = {'prompts': {'listChanged': True}}
fields = [{'name': 'place', 'required': True}, {'name': 'season'}]
ready = False


def write(payload):
    print(json.dumps({'jsonrpc': '2.0', **payload}, ensure_ascii=False), flush=True)


for line in sys.stdin:
    request = json.loads(line)
    method, args = request['method'], request.get('params', {})
    with Path(journal).open('a') as out:
        out.write(json.dumps(request, ensure_ascii=False) + '\n')
    if method == 'server/discover':
        if mode != 'modern':
            write({'id': request['id'], 'error': {'code': -32601, 'message': 'Unknown method'}})
            continue
        ready = True
        result = {'supportedVersions': [version], 'capabilities': caps}
    elif method == 'initialize':
        result = {'protocolVersion': version, 'serverInfo': {'name': 'field-notes', 'version': '1'}, 'capabilities': caps}
    elif method == 'notifications/initialized':
        ready = True
        continue
    elif method == 'prompts/list' and ready:
        if 'cursor' in args:
            assert args['cursor'] == 'page-two'
            result = {'prompts': [{'name': 'quiet'}]}
        else:
            result = {'prompts': [{'name': 'visit', 'title': '参访提纲', 'arguments': fields}], 'nextCursor': 'page-two'}
    elif method == 'prompts/get' and ready:
        place = args.get('arguments', {}).get('place', '')
        if place == 'refresh':
            write({'method': 'notifications/prompts/list_changed'})
        messages = [{'role': 'assistant', 'content': {'type': 'text', 'text': '助手示例'}},
                    {'role': 'user', 'content': {'type': 'text', 'text': '参访 ' + place}},
                    {'role': 'user', 'content': {'type': 'resource', 'resource': {'uri': 'field://note', 'text': '记录潮位'}}},
                    {'role': 'user', 'content': {'type': 'image', 'mimeType': 'image/png', 'data': 'YWJj'}}]
        result = {'messages': messages}
        if place == 'bad-role':
            messages[0]['role'] = 'system'
    else:
        write({'id': request['id'], 'error': {'code': -32601, 'message': 'Unknown method'}})
        continue
    if mode == 'modern':
        assert args['_meta']['io.modelcontextprotocol/protocolVersion'] == version
        result['resultType'] = 'complete'
    write({'id': request['id'], 'result': result})
