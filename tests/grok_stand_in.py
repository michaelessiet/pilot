#!/usr/bin/env python3
"""A stand-in for Grok Build (`grok agent stdio`), for Pilot Code's tests: it speaks the Agent Client
Protocol in the order and with the names that xAI's own program has (its source, September 2026). No
account, no model and no network. `grok_stand_in.py FOLDER SCENE ...` writes what it is sent to FOLDER/sent.
"""
import json
import os
import shlex
import sys
import threading
import time

at, what = sys.argv[1], sys.argv[2]
sent = open(at + '/sent', 'a')
def note(t):
    sent.write(t + '\n'); sent.flush()
note(json.dumps(sys.argv[3:]))
note('env ' + json.dumps(sorted(k for k in os.environ if k.startswith('GROK') or 'KEY' in k or 'TOKEN' in k)))
lock = threading.Lock()
def out(o):
    o['jsonrpc'] = '2.0'
    with lock: print(json.dumps(o), flush=True)
def read():
    l = sys.stdin.readline()
    if not l: sys.exit(0)
    note(l.strip())
    return json.loads(l)
S = 'a1b2-session'
n = [500]
aside = []
def up(k, p={}):
    u = dict(p); u['sessionUpdate'] = k
    out({'method':'session/update','params':{'sessionId':S,'update':u}})
def say(t): up('agent_message_chunk', {'content':{'type':'text','text':t}})
def ask(method, p):
    n[0] += 1
    p = dict(p); p['sessionId'] = S
    out({'id':n[0],'method':method,'params':p})
    while True:
        m = read()
        if m.get('id') == n[0] and 'method' not in m: return m
        aside.append(m)
OPTIONS = [{'optionId':'enable-always-approve','name':'always','kind':'allow_once'},{'optionId':'always-allow','name':'a','kind':'allow_always'},{'optionId':'allow-once','name':'y','kind':'allow_once'},{'optionId':'reject-once','name':'n','kind':'reject_once'}]
def tool(i, name, inp):
    up('tool_call', {'toolCallId':i,'title':name,'kind':'other','status':'pending','rawInput':inp})
def end(i, ok=True): up('tool_call_update', {'toolCallId':i,'status':'completed' if ok else 'failed'})
def may(i, name, inp):
    m = ask('session/request_permission', {'toolCall':{'toolCallId':i,'title':'Execute `x`','kind':'execute','rawInput':inp},'options':OPTIONS})
    return m['result']
def run(i, cmd):
    tool(i, 'run_terminal_command', {'command':cmd,'description':'x'})
    assert may(i, 'run_terminal_command', {'command':cmd})['outcome'] == {'outcome':'selected','optionId':'allow-once'}
    m = ask('terminal/create', {'command':"/bin/bash -lc " + shlex.quote(cmd),'args':[],'env':[],'cwd':os.getcwd(),'outputByteLimit':30000})
    if 'error' in m:
        end(i, False); return m['error']['message']
    t = {'terminalId':m['result']['terminalId']}
    w = ask('terminal/wait_for_exit', t)['result']
    o = ask('terminal/output', t)['result']
    ask('terminal/release', t)
    end(i)
    return '%s|%s' % (o['output'], w.get('exitCode'))
def begin(ways=('cached_token','grok.com')):
    while True:
        m = read(); k = m.get('method')
        if k == 'initialize': out({'id':m['id'],'result':{'protocolVersion':1,'agentCapabilities':{'loadSession':True},'authMethods':[{'id':w,'name':w} for w in ways],'_meta':{'agentVersion':'9.9','defaultAuthMethodId':(ways[0] if ways[0] in ('cached_token','xai.api_key') else None),'modelState':{'currentModelId':'grok-x','availableModels':[{'modelId':'grok-x','name':'Grok X','_meta':{'supportsReasoningEffort':True,'reasoningEfforts':[{'id':'low','value':'low'},{'id':'high','value':'high'}]}},{'modelId':'grok-y','name':'Grok Y'}]}}}})
        elif k == 'authenticate': out({'id':m['id'],'result':{}})
        elif k == 'session/new': out({'id':m['id'],'result':{'sessionId':S}})
        elif k == 'session/load':
            say('An old word.'); out({'id':m['id'],'result':{}})
        elif k == 'session/prompt': return m
def done(m, why='end_turn'): out({'id':m['id'],'result':{'stopReason':why}})


def work():
    m = begin()
    while True:
        text = m['params']['prompt'][0]['text']
        if text.endswith('again'):
            say('Still '); say('here.')
            done(m); m = begin(); continue
        up('agent_thought_chunk', {'content': {'type': 'text', 'text': 'Hm.'}})
        say('I will '); say('look.')
        here = os.getcwd()
        tool('t1', 'read_file', {'target_file': 'a.txt'})
        r = ask('fs/read_text_file', {'path': here + '/a.txt'})
        note('read ' + r['result']['content'])
        end('t1')
        tool('t0', 'todo_write', {})
        up('plan', {'entries': [{'content': 'Read', 'status': 'completed', 'priority': 'medium'}, {'content': 'Edit', 'status': 'in_progress', 'priority': 'medium'}]})
        end('t0')
        tool('t2', 'search_replace', {'file_path': 'a.txt', 'old_string': 'two', 'new_string': '2\n2b'})
        assert may('t2', 'search_replace', {})['outcome']['optionId'] == 'allow-once'
        old = ask('fs/read_text_file', {'path': here + '/a.txt'})['result']['content']
        assert 'result' in ask('fs/write_text_file', {'path': here + '/a.txt', 'content': old.replace('two', '2\n2b')})
        end('t2')
        tool('t3', 'search_replace', {'file_path': 'new/b.txt', 'old_string': '', 'new_string': 'x\n'})
        r = ask('fs/read_text_file', {'path': here + '/new/b.txt'})
        assert r['error']['code'] == -32002, r
        assert 'result' in ask('fs/write_text_file', {'path': here + '/new/b.txt', 'content': 'x\n'})
        end('t3')
        note('ran ' + run('t4', 'cat a.txt'))
        note('ran ' + run('t5', 'echo hi > c.txt; cat c.txt; exit 3'))
        note('ran ' + run('t6', 'git push'))
        # What it looks for by itself is never put to the person, and a file of theirs is.
        r = ask('fs/read_text_file', {'path': os.path.expanduser('~/.grok/AGENTS.md')})
        assert r['error']['code'] == -32002, r
        for i, name in (('t7', '/home/else/notes.txt'), ('t8', '.env')):
            tool(i, 'read_file', {'target_file': name})
            r = ask('fs/read_text_file', {'path': name if name[0] == '/' else here + '/' + name})
            note('no ' + r['error']['message'])
            end(i, False)
        tool('t9', 'run_terminal_command', {'command': 'npm start', 'is_background': True})
        r = ask('terminal/create', {'command': "/bin/zsh -lc 'npm start'", 'args': [], 'cwd': here})
        note('no ' + r['error']['message'])
        end('t9', False)
        tool('t10', 'web_search', {'query': 'uni'})
        end('t10')
        tool('t11', 'use_tool', {'tool_name': 'linear__save_issue', 'tool_input': {'title': 'x'}})
        r = may('t11', 'use_tool', {})
        assert r['outcome']['optionId'] == 'reject-once' and 'said no' in r['_meta']['followup_message'], r
        end('t11', False)
        say('Done.')
        done(m)
        m = begin()


def lent():
    import urllib.request
    while True:
        m = read()
        if m['method'] == 'session/new':
            s = m['params']['mcpServers'][0]
        if m['method'] == 'initialize':
            out({'id': m['id'], 'result': {'authMethods': [{'id': 'xai.api_key'}, {'id': 'grok.com'}]}})
        elif m['method'] == 'authenticate':
            out({'id': m['id'], 'result': {}})
        elif m['method'] == 'session/new':
            out({'id': m['id'], 'result': {'sessionId': S}})
        else:
            break
    word = s['headers'][0]['value']
    k = [0]

    def use(name, args):
        k[0] += 1
        i = 'u%d' % k[0]
        tool(i, 'use_tool', {'tool_name': s['name'] + '__' + name, 'tool_input': args})
        assert may(i, 'use_tool', {})['outcome']['optionId'] == 'allow-once'
        q = urllib.request.Request(s['url'], json.dumps({'jsonrpc': '2.0', 'id': k[0], 'method': 'tools/call', 'params': {'name': name, 'arguments': args}}).encode(), {'Authorization': word, 'Content-Type': 'application/json', 'Accept': 'application/json, text/event-stream'})
        b = urllib.request.build_opener(urllib.request.ProxyHandler({})).open(q, timeout=30).read().decode()
        t = json.loads(b[b.index('data: ') + 6:].strip() if 'data: ' in b else b)['result']['content'][0]['text']
        end(i)
        say(t)
    use('notes_echo', {'text': 'hello'})
    use('notes_send_note', {'to': 'Sam', 'text': 'hi'})
    use('notes_send_note', {'to': 'Ana', 'text': 'never'})
    done(m)


def goes_on():
    import subprocess
    m = begin()
    c = subprocess.Popen(['sleep', '60'])
    open(at + '/child', 'w').write(str(c.pid))

    def on():
        for i in range(2000):
            say('w%d ' % i); time.sleep(0.01)
    threading.Thread(target=on, daemon=True).start()
    while True:
        q = read()
        if what == 'polite' and q.get('method') == 'session/cancel':
            say('LATE')
            done(m, 'cancelled')


def steered():
    """Words in between: read in the turn, or after its last look as a turn of their own."""
    m = begin()
    say('One. ')
    q = read()
    assert q['method'] == '_x.ai/interject', q
    if what == 'older':
        out({'id': q['id'], 'error': {'code': -32601, 'message': 'Method not found'}})
        done(m)
        m = begin()
        say('Then: ' + m['params']['prompt'][0]['text'])
        done(m)
    else:
        out({'id': q['id'], 'result': {'result': {'status': 'queued'}}})
        if what == 'steered':
            say('Heard: ' + q['params']['text'])
            done(m)
        else:
            done(m)
            out({'method': '_x.ai/session/prompt_complete', 'params': {'sessionId': S, 'promptId': m['params']['_meta']['promptId']}})
            time.sleep(0.3)
            say('Late: ' + q['params']['text'])
            time.sleep(0.1)
            out({'method': '_x.ai/session/prompt_complete', 'params': {'sessionId': S, 'promptId': 'interject-fallback-1'}})
    begin()


def drops():
    """The line to Grok drops, and then the program itself ends, before it can go on."""
    times = open(at + '/sent').read().count('"session/prompt"')
    m = begin()
    if times == 0:
        say('Half a')
        out({'id': m['id'], 'error': {'code': -32603, 'message': 'Internal error', 'data': {'message': 'connection reset by peer'}}})
        m = begin()
        sys.stderr.write('connection closed\n')
        sys.exit(1)
    say('Whole.')
    done(m)
    begin()


def limit():
    m = begin()
    out({'id': m['id'], 'error': {'code': -32003, 'message': 'Rate limited', 'data': {'message': 'You have hit the weekly limit for your plan. Upgrade at https://grok.com/supergrok'}}})
    begin()


def lines():
    """Runs the commands in FOLDER/lines, then has each file in FOLDER/writes written."""
    m = begin()
    for k, l in enumerate(json.load(open(at + '/lines'))):
        note('ran ' + run('l%d' % k, l))
    if os.path.exists(at + '/writes'):
        for k, f in enumerate(json.load(open(at + '/writes'))):
            tool('w%d' % k, 'search_replace', {'file_path': f, 'old_string': '', 'new_string': 'x'})
            r = ask('fs/write_text_file', {'path': os.path.join(os.getcwd(), f), 'content': 'x'})
            note('wrote ' + f if 'result' in r else 'no ' + r['error']['message'])
            end('w%d' % k, 'result' in r)
    done(m)
    begin()


def alone():
    m = begin()
    if what == 'grep':
        tool('g', 'grep', {'pattern': 'x'})
    else:
        tool('r', 'run_terminal_command', {'command': 'rm -rf x'})
        end('r')
    say('Done.')
    done(m)
    begin()


if 'agent' not in sys.argv:
    print('grok 9.9.0 (made up)')
elif what == 'out':
    begin(('grok.com',))
else:
    {'work': work, 'lines': lines, 'lent': lent, 'polite': goes_on, 'rude': goes_on, 'steered': steered, 'older': steered, 'late': steered, 'drops': drops, 'limit': limit, 'grep': alone, 'itself': alone}[what]()
