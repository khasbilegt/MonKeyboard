#!/usr/bin/env node
// Set the TestFlight "What to Test" notes on an uploaded build. altool uploads
// the binary only, so the notes go through the App Store Connect API after.
//
//   node tools/testflight-notes.mjs <build-number> <notes-file | -> [--version 0.1.0]
//   node tools/testflight-notes.mjs --list   # recent uploads, to find the
//                                            # previous build for a changelog
//
// --version disambiguates when two version trains share a build number
// (0.1.0 and the 0.1.1 decoder-experiment train both have a 110).
//
// Waits for the build to appear in App Store Connect (it shows up a few
// minutes after the upload), then writes the notes in the app's primary
// locale — creating that localization or updating it. Key and issuer come
// from ~/.appstoreconnect/config, the same API key archive-build.sh signs with.
import { readFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { sign } from 'node:crypto'

const APP_ID = '6793871466' // "Oneline Keyboard", com.oneline.mongolian
const args = process.argv.slice(2)
const versionAt = args.indexOf('--version')
const version = versionAt >= 0 ? args.splice(versionAt, 2)[1] : null
const [buildNumber, notesPath] = args
const listing = buildNumber === '--list'
if (!listing && (!buildNumber || !notesPath)) {
  console.error('usage: testflight-notes.mjs <build-number> <notes-file | -> | --list')
  process.exit(2)
}

const config = Object.fromEntries(
  readFileSync(`${homedir()}/.appstoreconnect/config`, 'utf8')
    .split('\n').filter(l => l.includes('='))
    .map(l => l.split('=').map(s => s.trim().replace(/^["']|["']$/g, ''))))
const key = readFileSync(
  `${homedir()}/.appstoreconnect/private_keys/AuthKey_${config.KEY_ID}.p8`, 'utf8')

function token() {
  const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url')
  const now = Math.floor(Date.now() / 1000)
  const body = `${b64({ alg: 'ES256', kid: config.KEY_ID, typ: 'JWT' })}.${b64({
    iss: config.ISSUER_ID, iat: now, exp: now + 1200, aud: 'appstoreconnect-v1',
  })}`
  const sig = sign('sha256', Buffer.from(body), { key, dsaEncoding: 'ieee-p1363' })
  return `${body}.${sig.toString('base64url')}`
}

async function api(method, path, body) {
  const res = await fetch(`https://api.appstoreconnect.apple.com${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, 'Content-Type': 'application/json' },
    body: body && JSON.stringify(body),
  })
  const text = await res.text()
  if (!res.ok) throw new Error(`${method} ${path} → ${res.status}\n${text}`)
  return text ? JSON.parse(text) : {}
}

if (listing) {
  const recent = await api('GET', `/v1/builds?filter[app]=${APP_ID}&sort=-uploadedDate` +
                                  '&limit=10&fields[builds]=version,processingState,uploadedDate,preReleaseVersion&include=preReleaseVersion&fields[preReleaseVersions]=version')
  for (const item of recent.data) {
    const b = item.attributes
    const trainId = item.relationships?.preReleaseVersion?.data?.id
    const train = recent.included?.find((x) => x.id === trainId)?.attributes?.version ?? '?'
    console.log(`${train} (${b.version})\t${b.processingState}\t${b.uploadedDate}`)
  }
  process.exit(0)
}

const notes = readFileSync(notesPath === '-' ? 0 : notesPath, 'utf8').trim()
if (!notes) throw new Error('notes are empty')
if (notes.length > 4000) throw new Error(`notes are ${notes.length} chars; TestFlight allows 4000`)

const app = await api('GET', `/v1/apps/${APP_ID}?fields[apps]=primaryLocale`)
const locale = app.data.attributes.primaryLocale

let build
for (let waited = 0; ; waited += 30) {
  const found = await api('GET',
    `/v1/builds?filter[app]=${APP_ID}&filter[version]=${buildNumber}&limit=1`
    + (version ? `&filter[preReleaseVersion.version]=${version}` : ''))
  build = found.data[0]
  if (build) break
  if (waited >= 45 * 60) throw new Error(`build ${buildNumber} never appeared`)
  console.log(`build ${buildNumber} not in App Store Connect yet, waiting…`)
  await new Promise(r => setTimeout(r, 30_000))
}

const existing = await api('GET', `/v1/builds/${build.id}/betaBuildLocalizations`)
const match = existing.data.find(l => l.attributes.locale === locale)
if (match) {
  await api('PATCH', `/v1/betaBuildLocalizations/${match.id}`, {
    data: { type: 'betaBuildLocalizations', id: match.id, attributes: { whatsNew: notes } },
  })
} else {
  await api('POST', '/v1/betaBuildLocalizations', {
    data: {
      type: 'betaBuildLocalizations',
      attributes: { locale, whatsNew: notes },
      relationships: { build: { data: { type: 'builds', id: build.id } } },
    },
  })
}
console.log(`What to Test set on build ${buildNumber} (${locale}, ` +
            `processing: ${build.attributes.processingState})`)
