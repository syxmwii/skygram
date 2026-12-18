// Books are opt-in. Verified Telegram IDs come exclusively from the existing
// profile credential. A guest secret grants deletion of that guest's posts only.
const reply = (value, status = 200) => Response.json(value, {status, headers: {
  'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff'
}})
const fail = (status, error) => reply({error}, status)
const read = async (kv, key) => {
  try { return JSON.parse(await kv.get(key)) } catch (error) {
    if (error instanceof SyntaxError) return null // pre-JSON badge records
    throw error
  }
}
const secret = /^[0-9a-f]{64}$/
const userID = /^[1-9]\d{0,15}$/
const maxAge = 90 * 86400

export async function guestbook(request, env, digest) {
  const url = new URL(request.url)
  const match = /^\/v1\/guestbooks\/([1-9]\d{0,15})(?:\/(\d{13}-[0-9a-f]{32}))?$/.exec(url.pathname)
  if (!match) return fail(404, 'not_found')
  const [, owner, entryID] = match
  const kv = env.BADGES, method = request.method
  const bookKey = 'book:' + owner
  const book = await read(kv, bookKey)
  const ownerHash = book?.enabled ? (await read(kv, 'badge:' + owner))?.profileHash : null
  const enabled = !!ownerHash && book.ownerHash === ownerHash && !!book.generation
  if (method === 'GET' && !entryID && (url.searchParams.get('status') === '1' || !enabled)) {
    return reply({enabled, entries: []})
  }
  if (request.headers.has('Origin') || request.headers.get('Sec-Fetch-Site') === 'cross-site') return fail(403, 'origin')
  const credential = request.headers.get('Authorization') || ''
  const account = request.headers.get('X-NortGram-Account') || ''
  let actor = null, profileHash = null
  if (credential || account) {
    const token = /^Bearer ([0-9a-f]{64})$/.exec(credential)
    if (!token || !userID.test(account)) return fail(403, 'unverified')
    profileHash = await digest(token[1])
    if ((await read(kv, 'badge:' + account))?.profileHash !== profileHash) return fail(403, 'unverified')
    actor = account
  }
  const guest = request.headers.get('X-NortGram-Guest') || ''
  const guestHash = secret.test(guest) ? await digest(owner + ':' + guest) : null
  const mine = entry => entry.author ? entry.author === actor : !!guestHash && guestHash === entry.guestHash
  const publicEntry = entry => ({id: entry.id, created: entry.created, text: entry.text, author: entry.author,
    guest: entry.guestHash?.slice(0, 6), mine: mine(entry)})
  // Rotating the owner's profile code must not republish a previous book.
  // A random generation also keeps profile hashes out of pagination cursors.
  const prefix = generation => `comment:${owner}:${generation}:`
  const readPage = async (generation, cursor) => {
    if (cursor && cursor.length > 1024) return fail(400, 'cursor')
    const namespace = prefix(generation)
    const page = await kv.list({prefix: namespace, cursor, limit: 25})
    const entries = await Promise.all(page.keys.filter(key => key.name.startsWith(namespace)).map(key => read(kv, key.name)))
    return reply({enabled: true, entries: entries.filter(Boolean).map(publicEntry), cursor: page.list_complete ? '' : page.cursor})
  }
  if (method === 'GET' && !entryID) {
    return readPage(book.generation, url.searchParams.get('cursor') || undefined)
  }
  if (method === 'DELETE' && entryID) {
    if (!book?.generation) return fail(404, 'not_found')
    const key = prefix(book.generation) + entryID
    const entry = await read(kv, key)
    if (!entry) return fail(404, 'not_found')
    if (actor !== owner && !mine(entry)) return fail(403, 'forbidden')
    await kv.delete(key)
    return reply({enabled, entries: []})
  }
  if (entryID || !['PUT','POST'].includes(method)) return fail(405, 'method')
  if (method === 'PUT' && actor !== owner) return fail(403, 'forbidden')
  if (method === 'POST' && !enabled) return fail(403, 'closed')
  if (method === 'POST' && !actor && !guestHash) return fail(403, 'unverified')
  const size = Number(request.headers.get('Content-Length'))
  if (!Number.isSafeInteger(size) || size <= 0 || size > 4096) return fail(413, 'size')
  const body = await request.json().catch(() => null)
  if (method === 'PUT') {
    if (typeof body?.enabled !== 'boolean') return fail(400, 'setting')
    const generation = book?.ownerHash === profileHash && book.generation ? book.generation : crypto.randomUUID()
    await kv.put(bookKey, JSON.stringify({enabled: body.enabled, ownerHash: profileHash, generation}))
    // Avoid reading back the possibly stale setting from another KV replica.
    return body.enabled ? readPage(generation) : reply({enabled: false, entries: []})
  }
  const text = typeof body?.text === 'string' ? body.text.trim() : ''
  if (!text || [...text].length > 500 || /[\x00-\x08\x0b-\x1f\x7f\u202a-\u202e\u2066-\u2069]/u.test(text)) return fail(400, 'text')
  // Rate-limit by the connecting network as well as identity, so generating
  // another anonymous credential does not reset the posting allowance.
  const ip = request.headers.get('CF-Connecting-IP')
  const buckets = ['identity:' + (actor || guestHash)]
  if (ip) buckets.push('address:' + await digest((env.ADMIN_KEY || 'guestbook') + ':guestbook:' + ip))
  for (const bucket of buckets) {
    const recent = await kv.list({prefix: 'bookrate:' + bucket + ':', limit: 5})
    if (recent.keys.length >= 5) return fail(429, 'rate')
  }
  const created = Date.now()
  const id = (9999999999999 - created).toString().padStart(13, '0') + '-' + crypto.randomUUID().replaceAll('-', '')
  const entry = {id, created, text, author: actor, guestHash: actor ? null : guestHash}
  for (const bucket of buckets) await kv.put('bookrate:' + bucket + ':' + id, '1', {expirationTtl: 60})
  await kv.put(prefix(book.generation) + id, JSON.stringify(entry), {expirationTtl: maxAge})
  return reply({enabled, entries: [publicEntry(entry)]})
}
