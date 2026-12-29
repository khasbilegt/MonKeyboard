import assert from 'node:assert/strict'
import { test } from 'node:test'
import { projectVersion, testflightNotes } from './release.mjs'

const notes = "## What's new\n\n- **Swipe:** `хайртай` comes first ([#12](https://example.com))\n\n## What to test\n\n- Swipe a long word\n"

test('Markdown becomes plain text', () => {
  assert.equal(testflightNotes(notes),
    "What's new:\n\n• Swipe: хайртай comes first (#12)\n\nWhat to test:\n\n• Swipe a long word")
})

test('both sections are required', () => {
  assert.throws(() => testflightNotes("## What's new\n\n- A\n"), /What to test/)
  assert.throws(() => testflightNotes("## What's new\n\n## What to test\n\n- A\n"), /What's new/)
})

test('what TestFlight refuses is caught here', () => {
  assert.throws(() => testflightNotes(`${notes}- ✓ done\n`), /refuses/)
  assert.throws(() => testflightNotes(`${notes}- a < b\n`), /refuses/)
  assert.throws(() => testflightNotes(notes + 'а'.repeat(4000)), /4000/)
})

test('digits, # and * are not emoji', () => {
  assert.match(testflightNotes(`${notes}- 123 # and 5 * 3\n`), /123 # and 5 \* 3/)
})

test('project.yml and the Xcode project agree', () => {
  assert.match(projectVersion(), /^\d+\.\d+\.\d+$/)
})
