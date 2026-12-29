#!/usr/bin/env node
// The version being released and its notes (docs/RELEASING.md).
//
//   node tools/release/release.mjs check             # used by CI on every PR
//   node tools/release/release.mjs version           # prints 0.1.3
//   node tools/release/release.mjs pending           # true if it has notes and no tag yet
//   node tools/release/release.mjs testflight-notes  # the notes as plain text
import { execFileSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../../', import.meta.url))
// Went out by hand, before releases had notes in the repository.
const lastWithoutNotes = '0.1.2'

export function projectVersion() {
  const inYml = readFileSync(`${root}project.yml`, 'utf8')
    .match(/^\s*MARKETING_VERSION:\s*"?([^"\s]+)"?/m)?.[1]
  if (!inYml) throw new Error('no MARKETING_VERSION in project.yml')
  const inXcode = [...readFileSync(`${root}MonKeyboard.xcodeproj/project.pbxproj`, 'utf8')
    .matchAll(/MARKETING_VERSION = "?([^";]+)"?;/g)].map((m) => m[1])
  if (!inXcode.length || inXcode.some((v) => v !== inYml)) {
    throw new Error(`project.yml says ${inYml}, the Xcode project says ${inXcode.join(', ')}`)
  }
  if (!/^\d+\.\d+\.\d+$/.test(inYml)) throw new Error(`${inYml} is not a version like 0.1.3`)
  return inYml
}

export const notesPath = (version) => `${root}releases/${version}.md`

const isTagged = (version) => execFileSync('git',
  ['ls-remote', '--tags', 'origin', `refs/tags/v${version}`], { cwd: root, encoding: 'utf8' }).trim() !== ''

/// GitHub shows the notes as Markdown; TestFlight takes plain text only, up to
/// 4000 characters, and turns down symbols such as emoji, ✓ and angle brackets.
export function testflightNotes(markdown) {
  for (const heading of ["What's new", 'What to test']) {
    const section = markdown.split(/^## /m).find((s) => s.startsWith(`${heading}\n`))
    if (!section?.slice(heading.length).trim()) throw new Error(`"## ${heading}" is missing or empty`)
  }
  const text = markdown
    .replace(/^#+ +(.+?):?$/gm, '$1:')
    .replace(/^[-*] +/gm, '• ')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/\*\*|`/g, '')
    .trim()
  const refused = text.match(/[<>]|\p{So}|\p{Extended_Pictographic}/gu)
  if (refused) throw new Error(`TestFlight refuses ${[...new Set(refused)].join(' ')}`)
  if (text.length > 4000) throw new Error(`${text.length} characters; TestFlight allows 4000`)
  return text
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const version = projectVersion()
  const path = notesPath(version)
  const notes = () => testflightNotes(readFileSync(path, 'utf8'))
  switch (process.argv[2]) {
    case 'check':
      if (existsSync(path)) notes()
      else if (version !== lastWithoutNotes) throw new Error(`releases/${version}.md is missing`)
      console.log(`${version}: ok`)
      break
    case 'version': console.log(version); break
    case 'pending': console.log(existsSync(path) && !isTagged(version)); break
    case 'testflight-notes': console.log(notes()); break
    default:
      console.error('usage: release.mjs check | version | pending | testflight-notes')
      process.exit(2)
  }
}
