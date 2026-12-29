#!/usr/bin/env node
// What altool leaves undone after an upload, through the App Store Connect API.
//
//   node tools/release/testflight.mjs uploaded <version> <build>   # true or false
//   node tools/release/testflight.mjs publish <version> <build> <notes-file>
//
// `publish` waits for Apple to process the build, writes "What to Test", adds
// the build to every external group and submits it for beta review. Internal
// testers get each build by themselves. Running it again is safe.
//
// Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the .p8 file).
import { sign } from 'node:crypto'
import { readFileSync } from 'node:fs'

const [command, version, buildNumber, notesFile] = process.argv.slice(2)
if (!['uploaded', 'publish'].includes(command) || !buildNumber || (command === 'publish' && !notesFile)) {
  console.error('usage: testflight.mjs uploaded <version> <build> | publish <version> <build> <notes-file>')
  process.exit(2)
}

const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH } = process.env
const key = readFileSync(ASC_KEY_PATH, 'utf8')
const bundleID = readFileSync(new URL('../../project.yml', import.meta.url), 'utf8')
  .match(/PRODUCT_BUNDLE_IDENTIFIER:\s*(\S+)/)[1]

function token() {
  const part = (o) => Buffer.from(JSON.stringify(o)).toString('base64url')
  const now = Math.floor(Date.now() / 1000)
  const body = `${part({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' })}.${part({
    iss: ASC_ISSUER_ID, iat: now, exp: now + 600, aud: 'appstoreconnect-v1',
  })}`
  return `${body}.${sign('sha256', Buffer.from(body), { key, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`
}

async function api(method, path, data) {
  const res = await fetch(`https://api.appstoreconnect.apple.com/v1/${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, 'Content-Type': 'application/json' },
    body: data && JSON.stringify({ data }),
  })
  const text = await res.text()
  if (!res.ok) throw new Error(`${method} ${path}: ${res.status}\n${text}`)
  return text ? JSON.parse(text) : {}
}

const app = (await api('GET', `apps?filter[bundleId]=${bundleID}&fields[apps]=bundleId,primaryLocale`))
  .data.find((a) => a.attributes.bundleId === bundleID)
if (!app) throw new Error(`no app ${bundleID} in App Store Connect`)

const findBuild = async () => (await api('GET', `builds?filter[app]=${app.id}&filter[version]=${buildNumber}` +
  `&filter[preReleaseVersion.version]=${version}&limit=1`)).data[0]

if (command === 'uploaded') {
  console.log(Boolean(await findBuild()))
  process.exit(0)
}

const minute = 60_000
async function until(what, limit, look) {
  const end = Date.now() + limit
  for (;;) {
    const found = await look()
    if (found) return found
    if (Date.now() > end) throw new Error(`gave up waiting: ${what}`)
    console.log(`waiting: ${what}`)
    await new Promise((r) => setTimeout(r, minute / 2))
  }
}

const build = await until('Apple is processing the build', 45 * minute, async () => {
  const found = await findBuild()
  const state = found?.attributes.processingState
  if (state && !['PROCESSING', 'VALID'].includes(state)) throw new Error(`the build is ${state}`)
  return state === 'VALID' && found
})

const whatsNew = readFileSync(notesFile, 'utf8').trim()
const locale = app.attributes.primaryLocale
const written = (await api('GET', `builds/${build.id}/betaBuildLocalizations`))
  .data.find((l) => l.attributes.locale === locale)
if (written) {
  await api('PATCH', `betaBuildLocalizations/${written.id}`,
    { type: 'betaBuildLocalizations', id: written.id, attributes: { whatsNew } })
} else {
  await api('POST', 'betaBuildLocalizations', {
    type: 'betaBuildLocalizations',
    attributes: { locale, whatsNew },
    relationships: { build: { data: { type: 'builds', id: build.id } } },
  })
}
console.log('What to Test is set')

const groups = (await api('GET', `betaGroups?filter[app]=${app.id}&filter[isInternalGroup]=false`)).data
for (const group of groups) {
  await api('POST', `betaGroups/${group.id}/relationships/builds`, [{ type: 'builds', id: build.id }])
  console.log(`added to ${group.attributes.name}`)
}

if (groups.length) {
  const state = await until('the build is not ready for beta review', 10 * minute, async () => {
    const { externalBuildState } = (await api('GET', `builds/${build.id}/buildBetaDetail`)).data.attributes
    return externalBuildState !== 'PROCESSING' && externalBuildState
  })
  if (state === 'READY_FOR_BETA_SUBMISSION') {
    await api('POST', 'betaAppReviewSubmissions', {
      type: 'betaAppReviewSubmissions',
      relationships: { build: { data: { type: 'builds', id: build.id } } },
    })
    console.log('submitted for beta review')
  } else {
    console.log(`not submitted for beta review: ${state}`)
  }
}
