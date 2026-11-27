"""A deterministic stdio MCP server used by the real process and chat tests."""
import datetime
import json
import os
import signal
import sys
import time

era, journal = sys.argv[1:3]
settings = sys.argv[3] if len(sys.argv) > 3 else None


def settings_value(name, default):
    if settings and os.path.exists(settings):
        with open(settings, encoding='utf-8') as data:
            return json.load(data).get(name, default)
    return default


def reverse_keys(value):
    if isinstance(value, dict):
        return {key: reverse_keys(value[key]) for key in reversed(value)}
    if isinstance(value, list):
        return [reverse_keys(item) for item in value]
    return value


def advertised_schema():
    if not settings:
        return schema
    value = {**schema, 'allOf': [{'type': 'object', 'title': 'Calendar'}],
             'examples': [{'date': '2024-01-05'}, {'date': '2024-01-08'}]}
    mode = settings_value('schema', 'original')
    if mode == 'reverse_array':
        value['examples'].reverse()
    return value if mode == 'original' else reverse_keys(value)


if era == 'configured':
    era = settings_value('protocol', 'legacy')
modern = '2026-07-28'
legacy = '2025-11-25'
list_reads = 0
initialized = False
ready = False
if era == 'finish_cleanup':
    signal.signal(signal.SIGTERM, lambda *_: None)
schema = {'type': 'object', 'properties': {'date': {'type': 'string', 'description': 'ISO calendar date'}}, 'required': ['date']}
for line in sys.stdin:
    req = json.loads(line)
    method = req.get('method')
    if not method:
        continue
    params = req.get('params', {})
    with open(journal, 'a', encoding='utf-8') as log:
        log.write(json.dumps({'pid': os.getpid(), 'method': method, 'params': params}, ensure_ascii=False) + '\n')
    if method == 'tools/list' and 'cursor' not in params:
        list_reads += 1
        gate = os.environ.get('CALENDAR_RELIST_GATE')
        if gate and list_reads > 1 and os.path.exists(gate):
            with open(gate + '.waiting', 'w') as marker:
                marker.write('waiting')
            while os.path.exists(gate):
                time.sleep(.01)
    result = {}
    error = None
    if method == 'server/discover':
        if era == 'silent':
            continue
        if era == 'unsupported':
            error = {'code': -32022, 'message': 'Unsupported protocol version', 'data': {'supported': ['2099-01-01']}}
        elif era in ('modern', 'finish_cleanup'):
            assert params['_meta']['io.modelcontextprotocol/protocolVersion'] == modern
            result = {'resultType': 'complete', 'supportedVersions': [modern], 'capabilities': {'tools': {}}, '_meta': {'io.modelcontextprotocol/serverInfo': {'name': 'calendar', 'version': '1'}}}
            ready = True
        else:
            error = {'code': -32602, 'message': 'Initialize first'}
    elif method == 'initialize' and era in ('legacy', 'silent', 'no_tools', 'many_pages'):
        initialized = True
        result = {'protocolVersion': legacy, 'serverInfo': {'name': 'calendar', 'version': '1'}, 'capabilities': {} if era == 'no_tools' else {'tools': {'listChanged': True}}}
    elif method == 'notifications/initialized':
        assert initialized
        ready = True
        continue
    elif method == 'notifications/cancelled':
        continue
    elif not ready:
        error = {'code': -32600, 'message': 'Session is not initialized'}
    elif method == 'tools/list' and era == 'finish_cleanup':
        result = {'resultType': 'complete', 'tools': []}
    elif method == 'tools/list' and era == 'many_pages':
        number = int(params.get('cursor', 0))
        time.sleep(.03)
        result = {'tools': [{'name': 'page_' + str(number), 'inputSchema': {'type': 'object'}}], 'nextCursor': str(number + 1)}
    elif method == 'tools/list':
        result = {'tools': [{'name': 'weekday', 'description': '按公历日期查询星期', 'inputSchema': advertised_schema()}], 'nextCursor': 'more'} if 'cursor' not in params else {'tools': [{'name': 'edition', 'description': '查询版本', 'inputSchema': {'type': 'object', 'properties': {}}}]}
    elif method == 'tools/call':
        if era == 'modern':
            assert params['_meta']['io.modelcontextprotocol/protocolVersion'] == modern
        args = params['arguments']
        if args.get('announce'):
            schema['properties']['date']['description'] = 'Revised ISO calendar date'
            print(json.dumps({'jsonrpc': '2.0', 'method': 'notifications/tools/list_changed'}), flush=True)
        if args.get('exit'):
            sys.exit(14)
        if args.get('delay'):
            time.sleep(args['delay'])
        if args.get('rpcError'):
            error = {'code': -32602, 'message': 'invalid arguments'}
        elif args.get('inputRequired'):
            result = {'resultType': 'input_required', 'inputRequests': {}}
        elif args.get('bad'):
            result = {'isError': True, 'content': [{'type': 'text', 'text': '无效日期'}]}
        else:
            value = datetime.date.fromisoformat(args.get('date', '2024-01-01')).isoweekday()
            label = os.environ.get('CALENDAR_NAME', '公历')
            result = {'content': [{'type': 'text', 'text': label + ' 星期' + str(value)}], 'structuredContent': {'weekday': value}}
    else:
        error = {'code': -32601, 'message': 'Method not found'}
    if 'id' in req:
        if era == 'modern' and error is None:
            result.setdefault('resultType', 'complete')
        out = {'jsonrpc': '2.0', 'id': req['id']}
        out.update({'error': error} if error else {'result': result})
        print(json.dumps(out, ensure_ascii=False), flush=True)
        if era == 'finish_cleanup' and method == 'tools/list':
            os.close(1)
            time.sleep(2.5)
            break
