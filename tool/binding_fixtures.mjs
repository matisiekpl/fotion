import { createRequire } from 'node:module'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const votionDirectory = process.env.VOTION_PATH || path.join(os.homedir(), 'repos', 'votion')
const require = createRequire(path.join(votionDirectory, 'package.json'))

const Y = require('yjs')
const { Schema } = require('prosemirror-model')
const { prosemirrorJSONToYXmlFragment, yXmlFragmentToProseMirrorRootNode, yXmlFragmentToProsemirrorJSON } = require('@tiptap/y-tiptap')

const identifier = { default: null }

const schema = new Schema({
  nodes: {
    doc: { content: 'block+' },
    paragraph: { content: 'inline*', group: 'block', attrs: { id: identifier } },
    heading: { content: 'inline*', group: 'block', attrs: { id: identifier, level: { default: 1 } } },
    bulletList: { content: 'listItem+', group: 'block', attrs: { id: identifier } },
    listItem: { content: 'paragraph block*', attrs: { id: identifier } },
    chart: { group: 'block', atom: true, attrs: { id: identifier, series: { default: [] } } },
    text: { group: 'inline' },
  },
  marks: {
    bold: {},
    link: { attrs: { href: {}, target: { default: null } }, inclusive: false },
    comment: { attrs: { id: { default: null } }, excludes: '' },
  },
})

const describe = fragment => ({
  document: yXmlFragmentToProseMirrorRootNode(fragment, schema).toJSON(),
  raw: yXmlFragmentToProsemirrorJSON(fragment),
  xml: fragment.toString(),
})

const [command, input, output] = process.argv.slice(2)

if (command === 'encode') {
  const document = new Y.Doc()
  prosemirrorJSONToYXmlFragment(schema, JSON.parse(fs.readFileSync(input, 'utf8')), document.getXmlFragment('doc'))
  fs.writeFileSync(output, Y.encodeStateAsUpdate(document))
  process.stdout.write(JSON.stringify(describe(document.getXmlFragment('doc'))))
} else if (command === 'decode') {
  const document = new Y.Doc()
  Y.applyUpdate(document, fs.readFileSync(input))
  process.stdout.write(JSON.stringify(describe(document.getXmlFragment('doc'))))
} else {
  process.stderr.write('usage: node tool/binding_fixtures.mjs encode <document.json> <update.bin> | decode <update.bin>\n')
  process.exit(1)
}
