import http from 'node:http';
import https from 'node:https';
import process from 'node:process';
import { StringDecoder } from 'node:string_decoder';
import { Buffer } from 'node:buffer';
import { generateKeyPairSync, randomBytes, sign } from 'node:crypto';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath, URL } from 'node:url';
import { GatewayTransport } from '../../gateway-transport.mjs';
export const executable = fileURLToPath(new URL(`../../../model-gateway/target/debug/teacell-model-gateway-poc${process.platform === 'win32' ? '.exe' : ''}`, import.meta.url));

export function openai(response, { text = '网关回复', tool = false, inputTokens = 20, finish = 'stop' } = {}) {
  response.writeHead(200, { 'content-type': 'text/event-stream' });
  const chunk = (delta, finish_reason = null) => response.write(`data: ${JSON.stringify({ id: 'fixture', object: 'chat.completion.chunk', created: 1, model: 'mock', choices: [{ index: 0, delta, finish_reason }] })}\n\n`);
  if (tool) chunk({ role: 'assistant', tool_calls: [{ index: 0, id: 'fixture-call', type: 'function', function: { name: typeof tool === 'object' ? tool.name : 'lookup_fixture', arguments: JSON.stringify(typeof tool === 'object' ? tool.args : {}) } }] });
  else { chunk({ role: 'assistant', content: text.slice(0, 2) }); chunk({ content: text.slice(2) }); }
  chunk({}, tool ? 'tool_calls' : finish);
  response.write(`data: ${JSON.stringify({ id: 'fixture', choices: [], usage: { prompt_tokens: inputTokens, completion_tokens: 5, total_tokens: inputTokens + 5 } })}\n\n`);
  response.end('data: [DONE]\n\n');
}
export function anthropic(response) {
  response.writeHead(200, { 'content-type': 'text/event-stream' });
  const event = data => response.write(`event: ${data.type}\ndata: ${JSON.stringify(data)}\n\n`);
  event({ type: 'message_start', message: { id: 'fixture', type: 'message', role: 'assistant', model: 'mock', content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 20, output_tokens: 0 } } });
  event({ type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
  event({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: '网关回复' } });
  event({ type: 'content_block_stop', index: 0 });
  event({ type: 'message_delta', delta: { stop_reason: 'end_turn', stop_sequence: null }, usage: { output_tokens: 5 } });
  event({ type: 'message_stop' });
  response.end();
}

// Generates the loopback HTTPS identity per test run, so no private key is
// stored in the repository. The certificate mirrors the previously checked-in
// test identity: RSA 2048, CN=127.0.0.1, SAN IP:127.0.0.1, serverAuth only.
function selfSignedTlsIdentity() {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048, publicExponent: 0x10001 });
  const length = value => {
    if (value < 0x80) return Buffer.from([value]);
    const bytes = [];
    for (; value > 0; value >>= 8) bytes.unshift(value & 0xff);
    return Buffer.from([0x80 | bytes.length, ...bytes]);
  };
  const der = (tag, content) => Buffer.concat([Buffer.from([tag]), length(content.length), content]);
  const sequence = (...items) => der(0x30, Buffer.concat(items));
  const set = (...items) => der(0x31, Buffer.concat(items));
  const oid = dotted => {
    const parts = dotted.split('.').map(Number);
    const body = [40 * parts[0] + parts[1]];
    for (const part of parts.slice(2)) {
      const bytes = [part & 0x7f];
      for (let value = part >> 7; value > 0; value >>= 7) bytes.unshift((value & 0x7f) | 0x80);
      body.push(...bytes);
    }
    return der(0x06, Buffer.from(body));
  };
  const utf8 = text => der(0x0c, Buffer.from(text, 'utf8'));
  const integer = bytes => {
    let body = bytes;
    while (body.length > 1 && body[0] === 0) body = body.subarray(1);
    return der(0x02, body[0] & 0x80 ? Buffer.concat([Buffer.from([0]), body]) : body);
  };
  const utcTime = date => der(0x17, Buffer.from(`${date.toISOString().replace(/[-:T]/g, '').slice(2, 14)}Z`));
  const bitString = bytes => der(0x03, Buffer.concat([Buffer.from([0]), bytes]));
  const octetString = bytes => der(0x04, bytes);
  const boolean = value => der(0x01, Buffer.from([value ? 0xff : 0x00]));
  const explicit = (tag, content) => der(0xa0 | tag, content);
  const nullValue = Buffer.from([0x05, 0x00]);
  const name = sequence(set(sequence(oid('2.5.4.3'), utf8('127.0.0.1'))));
  const signatureAlgorithm = sequence(oid('1.2.840.113549.1.1.11'), nullValue);
  const serialNumber = randomBytes(8);
  serialNumber[0] &= 0x7f;
  if (serialNumber.every(byte => byte === 0)) serialNumber[7] = 1;
  const now = Date.now();
  const extensions = sequence(
    sequence(oid('2.5.29.19'), boolean(true), octetString(sequence())),
    sequence(oid('2.5.29.15'), boolean(true), octetString(bitString(Buffer.from([0xa0])))),
    sequence(oid('2.5.29.37'), boolean(true), octetString(sequence(oid('1.3.6.1.5.5.7.3.1')))),
    sequence(oid('2.5.29.17'), octetString(sequence(der(0x87, Buffer.from([127, 0, 0, 1]))))),
  );
  const certificate = sequence(
    explicit(0, integer(Buffer.from([2]))),
    integer(serialNumber),
    signatureAlgorithm,
    name,
    sequence(utcTime(new Date(now - 86_400_000)), utcTime(new Date(now + 365 * 86_400_000))),
    name,
    publicKey.export({ type: 'spki', format: 'der' }),
    explicit(3, extensions),
  );
  const signature = sign('sha256', certificate, privateKey);
  return {
    key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
    cert: `-----BEGIN CERTIFICATE-----\n${sequence(certificate, signatureAlgorithm, bitString(signature)).toString('base64').match(/.{1,64}/g).join('\n')}\n-----END CERTIFICATE-----\n`,
  };
}

export async function fixture(t, respond = (_request, response) => openai(response), { governed = false, revision = 1, fixtureProxyUrl, tls = false, trustTls = true } = {}) {
  if (!Number.isSafeInteger(revision) || revision < 1 || revision > 0xffffffff) throw new Error('INVALID_FIXTURE_REVISION');
  const received = [];
  const handle = async (incoming, response) => {
    let body = '';
    const decoder = new StringDecoder('utf8');
    for await (const chunk of incoming) body += decoder.write(chunk);
    body += decoder.end();
    received.push({ url: incoming.url, headers: incoming.headers, body: JSON.parse(body), secure: incoming.socket.encrypted === true });
    respond(incoming, response, received.length);
  };
  const directory = await mkdtemp(join(tmpdir(), 'teacell-gateway-'));
  const identity = tls ? selfSignedTlsIdentity() : undefined;
  if (identity) await writeFile(join(directory, 'fixture-cert.pem'), identity.cert);
  const server = tls
    ? https.createServer({ key: identity.key, cert: identity.cert }, handle)
    : http.createServer(handle);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const policyPath = join(directory, 'fixture-policy.json');
  if (governed) await writeFile(policyPath, JSON.stringify({ revision, enabled: true }));
  const bridge = new GatewayTransport(executable, server.address().port, {
    fixturePolicyPath: governed ? policyPath : undefined,
    fixtureProxyUrl,
    fixtureTlsCaPath: tls && trustTls ? join(directory, 'fixture-cert.pem') : undefined,
    fixtureScheme: tls ? 'https' : 'http',
    fixtureWorkingDirectory: directory,
    fixtureRevision: revision,
  });
  t.after(async () => {
    await bridge.close();
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    await rm(directory, { recursive: true, force: true });
  });
  await bridge.ready;
  return { bridge, directory, received, policyPath, port: server.address().port, server, secure: tls };
}

