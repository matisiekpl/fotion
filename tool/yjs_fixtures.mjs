import { createRequire } from 'node:module'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const scriptDirectory = path.dirname(fileURLToPath(import.meta.url))
const projectDirectory = path.resolve(scriptDirectory, '..')
const votionDirectory = process.env.VOTION_PATH || path.join(os.homedir(), 'repos', 'votion')
const require = createRequire(path.join(votionDirectory, 'package.json'))

const Y = require('yjs')
const encoding = require('lib0/encoding')
const awarenessProtocol = require('y-protocols/awareness')

const fixturesDirectory = path.join(projectDirectory, 'test', 'fixtures', 'yjs')
const fromDartDirectory = path.join(fixturesDirectory, 'from_dart')

const toHex = bytes => Buffer.from(bytes).toString('hex')

const writeBinary = (name, bytes) => {
  const target = path.join(fixturesDirectory, name)
  fs.mkdirSync(path.dirname(target), { recursive: true })
  fs.writeFileSync(target, Buffer.from(bytes))
}

const writeJson = (name, value) => {
  const target = path.join(fixturesDirectory, name)
  fs.mkdirSync(path.dirname(target), { recursive: true })
  fs.writeFileSync(target, JSON.stringify(value, null, 2) + '\n')
}

const plain = value => {
  if (value instanceof Uint8Array) {
    return { __bytes: Array.from(value) }
  }
  if (value instanceof Y.AbstractType) {
    return treeOf(value)
  }
  if (Array.isArray(value)) {
    return value.map(plain)
  }
  if (value !== null && typeof value === 'object') {
    const result = {}
    for (const key of Object.keys(value)) {
      result[key] = plain(value[key])
    }
    return result
  }
  return value === undefined ? null : value
}

const treeOf = type => {
  if (type instanceof Y.XmlElement) {
    return { type: 'element', nodeName: type.nodeName, attributes: plain(type.getAttributes()), children: type.toArray().map(treeOf) }
  }
  if (type instanceof Y.XmlText) {
    return { type: 'text', delta: plain(type.toDelta()) }
  }
  if (type instanceof Y.XmlFragment) {
    return { type: 'fragment', children: type.toArray().map(treeOf) }
  }
  if (type instanceof Y.Text) {
    return { type: 'ytext', delta: plain(type.toDelta()) }
  }
  if (type instanceof Y.Map) {
    const entries = {}
    type.forEach((value, key) => { entries[key] = plain(value) })
    return { type: 'map', entries }
  }
  if (type instanceof Y.Array) {
    return { type: 'array', values: type.toArray().map(plain) }
  }
  return { type: 'unknown' }
}

const stateVectorJson = document => {
  const result = {}
  Y.decodeStateVector(Y.encodeStateVector(document)).forEach((clock, client) => { result[client] = clock })
  return result
}

const snapshotOf = (document, keys) => {
  const result = {}
  for (const [key, kind] of Object.entries(keys)) {
    if (kind === 'fragment') result[key] = treeOf(document.getXmlFragment(key))
    if (kind === 'map') result[key] = treeOf(document.getMap(key))
    if (kind === 'array') result[key] = treeOf(document.getArray(key))
    if (kind === 'text') result[key] = treeOf(document.getText(key))
  }
  return result
}

const canonical = value => {
  if (Array.isArray(value)) return value.map(canonical)
  if (value !== null && typeof value === 'object') {
    const result = {}
    for (const key of Object.keys(value).sort()) result[key] = canonical(value[key])
    return result
  }
  return value
}

const sameJson = (first, second) => JSON.stringify(canonical(first)) === JSON.stringify(canonical(second))

const sync = (source, target) => {
  Y.applyUpdate(target, Y.encodeStateAsUpdate(source, Y.encodeStateVector(target)), 'remote')
}

const generatePrimitives = () => {
  const cases = []
  const encode = (kind, value, write) => {
    const encoder = encoding.createEncoder()
    write(encoder)
    cases.push({ kind, value, hex: toHex(encoding.toUint8Array(encoder)) })
  }
  for (const value of [0, 1, 127, 128, 255, 256, 16383, 16384, 2 ** 31 - 1, 2 ** 32 - 1, 2 ** 32, 2 ** 53 - 1]) {
    encode('varUint', value, encoder => encoding.writeVarUint(encoder, value))
  }
  for (const value of [0, 1, -1, 63, 64, -63, -64, 8191, -8192, 2 ** 31 - 1, -(2 ** 31), 2 ** 40, -(2 ** 40)]) {
    encode('varInt', value, encoder => encoding.writeVarInt(encoder, value))
  }
  for (const value of ['', 'hello', 'zażółć gęślą jaźń', 'emoji 😀 and 𝄞', '\n\t"quoted"']) {
    encode('varString', value, encoder => encoding.writeVarString(encoder, value))
  }
  const anyValues = [
    null, true, false, 0, 1, -1, 63, 64, -64, 2147483647, -2147483647, -2147483648, 4294967296, 2 ** 40 + 1,
    1.5, -0.5, 0.1, 1e300, 3000000000, '', 'text', 'zażółć 😀',
    [], [1, 'a', [null, true]], {}, { a: 1, b: { c: [true, 2.5] }, d: null }
  ]
  for (const value of anyValues) {
    encode('any', value, encoder => encoding.writeAny(encoder, value))
  }
  encode('anyBytes', [1, 2, 3, 255], encoder => encoding.writeAny(encoder, new Uint8Array([1, 2, 3, 255])))
  encode('anyBigInt', '-1234567890123456789', encoder => encoding.writeAny(encoder, -1234567890123456789n))
  writeJson('primitives.json', cases)
}

const buildCollaborativeDocument = () => {
  const first = new Y.Doc()
  first.clientID = 1
  const second = new Y.Doc()
  second.clientID = 2
  const updates = []
  first.on('update', update => { updates.push(update) })
  const fragment = first.getXmlFragment('doc')

  first.transact(() => {
    const heading = new Y.XmlElement('heading')
    heading.setAttribute('level', 2)
    heading.setAttribute('id', 'h-1')
    heading.setAttribute('textAlign', null)
    const headingText = new Y.XmlText()
    heading.insert(0, [headingText])
    const paragraph = new Y.XmlElement('paragraph')
    paragraph.setAttribute('data', { list: [1, 2.5, { x: 'y' }], flag: true, nothing: null })
    paragraph.setAttribute('ratio', 0.1)
    paragraph.setAttribute('count', 3000000000)
    paragraph.setAttribute('indent', -5)
    const paragraphText = new Y.XmlText()
    paragraph.insert(0, [paragraphText])
    fragment.insert(0, [heading, paragraph])
    headingText.insert(0, 'Hello World')
    headingText.format(6, 5, { bold: true })
    paragraphText.insert(0, 'Link here 😀 emoji', {})
    paragraphText.format(0, 4, { link: { href: 'https://example.dev', title: 'Example' } })
  }, 'local')

  first.transact(() => {
    const list = new Y.XmlElement('bulletList')
    const listItem = new Y.XmlElement('listItem')
    const itemParagraph = new Y.XmlElement('paragraph')
    const itemText = new Y.XmlText('item one')
    itemParagraph.insert(0, [itemText])
    listItem.insert(0, [itemParagraph])
    list.insert(0, [listItem])
    fragment.insert(2, [list])
  }, 'local')

  sync(first, second)
  const checkpoint = Y.encodeStateAsUpdate(first)
  const checkpointVector = Y.encodeStateVector(first)

  const firstHeadingText = fragment.get(0).get(0)
  const secondFragment = second.getXmlFragment('doc')
  const secondHeadingText = secondFragment.get(0).get(0)
  firstHeadingText.insert(0, 'A:', { italic: true })
  secondHeadingText.insert(0, 'B:')
  secondHeadingText.format(2, 5, { underline: true })
  const secondParagraphText = secondFragment.get(1).get(0)
  secondParagraphText.delete(5, 5)
  secondFragment.get(1).setAttribute('ratio', 0.75)
  first.transact(() => {
    fragment.get(2).get(0).get(0).get(0).insert(8, ' and two')
    fragment.get(0).setAttribute('level', 3)
  }, 'local')
  first.transact(() => {
    const quote = new Y.XmlElement('blockquote')
    const quoteParagraph = new Y.XmlElement('paragraph')
    quoteParagraph.insert(0, [new Y.XmlText('to be removed')])
    quote.insert(0, [quoteParagraph])
    fragment.insert(3, [quote])
  }, 'local')
  first.transact(() => { fragment.delete(3, 1) }, 'local')

  sync(second, first)
  sync(first, second)

  if (!sameJson(treeOf(fragment), treeOf(secondFragment))) {
    throw new Error('JS documents did not converge')
  }

  writeBinary('collab.bin', Y.encodeStateAsUpdate(first))
  writeBinary('collab_state_vector.bin', Y.encodeStateVector(first))
  writeBinary('collab_checkpoint.bin', checkpoint)
  writeBinary('collab_diff.bin', Y.encodeStateAsUpdate(first, checkpointVector))
  writeBinary('collab_second.bin', Y.encodeStateAsUpdate(second))
  fs.rmSync(path.join(fixturesDirectory, 'collab_updates'), { recursive: true, force: true })
  updates.forEach((update, index) => writeBinary(path.join('collab_updates', String(index).padStart(3, '0') + '.bin'), update))
  writeJson('collab.json', {
    tree: treeOf(fragment),
    string: fragment.toString(),
    stateVector: stateVectorJson(first),
    updateCount: updates.length,
    checkpointTree: (() => {
      const document = new Y.Doc()
      Y.applyUpdate(document, checkpoint)
      return treeOf(document.getXmlFragment('doc'))
    })()
  })
}

const buildMapArrayDocument = () => {
  const document = new Y.Doc()
  document.clientID = 5
  const map = document.getMap('map')
  const array = document.getArray('array')
  const text = document.getText('text')
  document.transact(() => {
    map.set('string', 'value')
    map.set('integer', 42)
    map.set('negative', -7)
    map.set('float', 2.25)
    map.set('double', 0.3)
    map.set('boolean', false)
    map.set('null', null)
    map.set('object', { nested: { deep: [1, 2, 3] }, label: 'x' })
    map.set('list', ['a', 1, null])
    map.set('bytes', new Uint8Array([9, 8, 7]))
    const nested = new Y.Map()
    nested.set('inner', 'yes')
    map.set('nestedMap', nested)
    map.set('overwritten', 'first')
  })
  map.set('overwritten', 'second')
  map.delete('negative')
  array.insert(0, [1, 'two', { three: 3 }, [4]])
  const nestedArray = new Y.Array()
  nestedArray.insert(0, ['x', 'y'])
  array.push([nestedArray, true])
  array.delete(1, 1)
  text.insert(0, 'Plain bold ')
  text.format(6, 4, { bold: true })
  text.insertEmbed(11, { image: 'picture.png' })
  text.insert(12, ' tail', { color: '#ff0000' })
  writeBinary('map_array.bin', Y.encodeStateAsUpdate(document))
  writeJson('map_array.json', {
    snapshot: snapshotOf(document, { map: 'map', array: 'array', text: 'text' }),
    mapJson: plain(map.toJSON()),
    arrayJson: plain(array.toJSON()),
    textString: text.toString(),
    stateVector: stateVectorJson(document)
  })
}

const buildRelativePositions = () => {
  const document = new Y.Doc()
  document.clientID = 7
  const fragment = document.getXmlFragment('doc')
  const paragraph = new Y.XmlElement('paragraph')
  const text = new Y.XmlText()
  paragraph.insert(0, [text])
  fragment.insert(0, [paragraph, new Y.XmlElement('horizontalRule')])
  text.insert(0, 'abc')
  text.insert(3, 'def')
  const before = Y.encodeStateAsUpdate(document)
  const requests = [
    { target: 'text', index: 2, assoc: 0 },
    { target: 'text', index: 6, assoc: 0 },
    { target: 'text', index: 6, assoc: -1 },
    { target: 'text', index: 0, assoc: -1 },
    { target: 'text', index: 4, assoc: -1 },
    { target: 'fragment', index: 1, assoc: 0 },
    { target: 'fragment', index: 2, assoc: 0 }
  ]
  const positions = requests.map(request => {
    const type = request.target === 'text' ? text : fragment
    const position = Y.createRelativePositionFromTypeIndex(type, request.index, request.assoc)
    return { ...request, json: Y.relativePositionToJSON(position), hex: toHex(Y.encodeRelativePosition(position)), position }
  })
  const other = new Y.Doc()
  other.clientID = 8
  Y.applyUpdate(other, before)
  other.getXmlFragment('doc').get(0).get(0).insert(0, 'XYZ')
  Y.applyUpdate(document, Y.encodeStateAsUpdate(other))
  text.delete(4, 2)
  fragment.insert(0, [new Y.XmlElement('paragraph')])
  const after = Y.encodeStateAsUpdate(document)
  writeBinary('relative_before.bin', before)
  writeBinary('relative_after.bin', after)
  writeJson('relative.json', positions.map(({ position, ...rest }) => {
    const absolute = Y.createAbsolutePositionFromRelativePosition(position, document)
    return { ...rest, absoluteAfter: absolute === null ? null : absolute.index }
  }))
}

const textOperations = [
  { op: 'insert', index: 0, text: 'Hello world' },
  { op: 'format', index: 0, length: 5, attributes: { bold: true } },
  { op: 'insert', index: 5, text: ',' },
  { op: 'insert', index: 2, text: 'XX' },
  { op: 'insert', index: 0, text: 'Start ', attributes: { italic: true } },
  { op: 'format', index: 3, length: 8, attributes: { bold: null, link: { href: 'https://a.dev', title: 'A' } } },
  { op: 'delete', index: 4, length: 3 },
  { op: 'format', index: 0, length: 20, attributes: { italic: null } },
  { op: 'insertEmbed', index: 2, embed: { mention: 'user-1' }, attributes: { bold: true } },
  { op: 'insert', index: 0, text: '😀😀' },
  { op: 'delete', index: 1, length: 2 },
  { op: 'format', index: 30, length: 3, attributes: { bold: true } },
  { op: 'applyDelta', delta: [{ retain: 3 }, { insert: 'delta', attributes: { code: true } }, { retain: 2, attributes: { bold: true } }, { delete: 1 }] },
  { op: 'format', index: 0, length: 4, attributes: { link: { href: 'https://a.dev', title: 'A' } } },
  { op: 'insert', index: 6, text: 'mid' },
  { op: 'setAttribute', key: 'lang', value: 'pl' },
  { op: 'delete', index: 0, length: 6 },
  { op: 'removeAttribute', key: 'lang' }
]

const applyTextOperation = (text, operation) => {
  switch (operation.op) {
    case 'insert': return operation.attributes === undefined ? text.insert(operation.index, operation.text) : text.insert(operation.index, operation.text, operation.attributes)
    case 'format': return text.format(operation.index, operation.length, operation.attributes)
    case 'delete': return text.delete(operation.index, operation.length)
    case 'insertEmbed': return text.insertEmbed(operation.index, operation.embed, operation.attributes)
    case 'applyDelta': return text.applyDelta(operation.delta)
    case 'setAttribute': return text.setAttribute(operation.key, operation.value)
    case 'removeAttribute': return text.removeAttribute(operation.key)
  }
}

const buildTextOperations = () => {
  const document = new Y.Doc()
  document.clientID = 11
  const fragment = document.getXmlFragment('doc')
  const paragraph = new Y.XmlElement('paragraph')
  const text = new Y.XmlText()
  paragraph.insert(0, [text])
  fragment.insert(0, [paragraph])
  let events = []
  fragment.observeDeep(deepEvents => {
    events = deepEvents.map(event => ({
      path: event.path,
      delta: plain(event.delta),
      keys: Array.from(event.keys.entries()).map(([key, change]) => ({ key, action: change.action, oldValue: plain(change.oldValue) }))
    }))
  })
  const steps = []
  for (const operation of textOperations) {
    events = []
    applyTextOperation(text, operation)
    steps.push({ operation, delta: plain(text.toDelta()), length: text.length, string: text.toString(), events })
  }
  writeJson('text_operations.json', steps)
  writeBinary('text_operations.bin', Y.encodeStateAsUpdate(document))
}

const buildAwareness = () => {
  const document = new Y.Doc()
  document.clientID = 42
  const awareness = new awarenessProtocol.Awareness(document)
  awareness.setLocalState({
    user: { name: 'Ada', color: '#ff0000' },
    cursor: { anchor: { type: { client: 1, clock: 2 }, tname: null, item: { client: 1, clock: 5 }, assoc: 0 }, head: null }
  })
  awareness.setLocalStateField('typing', true)
  const update = awarenessProtocol.encodeAwarenessUpdate(awareness, [42])
  writeBinary('awareness.bin', update)
  writeJson('awareness.json', { clientID: 42, clock: awareness.meta.get(42).clock, state: awareness.getLocalState() })
  awarenessProtocol.removeAwarenessStates(awareness, [42], 'test')
  writeBinary('awareness_removed.bin', awarenessProtocol.encodeAwarenessUpdate(awareness, [42]))
  awareness.destroy()
}

const verifyFromDart = () => {
  if (!fs.existsSync(fromDartDirectory)) {
    console.log('No Dart fixtures found in ' + fromDartDirectory)
    return true
  }
  let allPassed = true
  const descriptors = fs.readdirSync(fromDartDirectory).filter(name => name.endsWith('.json')).sort()
  for (const descriptorName of descriptors) {
    const name = descriptorName.replace(/\.json$/, '')
    const descriptor = JSON.parse(fs.readFileSync(path.join(fromDartDirectory, descriptorName), 'utf8'))
    try {
      let passed = false
      let note = ''
      if (descriptor.kind === 'doc' || descriptor.kind === 'updates') {
        const document = new Y.Doc()
        const files = descriptor.kind === 'doc' ? [name + '.bin'] : descriptor.files
        for (const file of files) {
          Y.applyUpdate(document, new Uint8Array(fs.readFileSync(path.join(fromDartDirectory, file))))
        }
        const snapshot = snapshotOf(document, descriptor.keys)
        const pendingClean = document.store.pendingStructs === null && document.store.pendingDs === null
        passed = sameJson(snapshot, descriptor.expected) && sameJson(stateVectorJson(document), descriptor.stateVector) && pendingClean
        if (descriptor.kind === 'doc') {
          const original = new Uint8Array(fs.readFileSync(path.join(fromDartDirectory, name + '.bin')))
          note = Buffer.compare(Buffer.from(Y.encodeStateAsUpdate(document)), Buffer.from(original)) === 0 ? ' (byte-identical re-encoding)' : ' (re-encoding differs)'
        }
        if (!passed) {
          note += '\n  expected: ' + JSON.stringify(canonical(descriptor.expected)) + '\n  actual:   ' + JSON.stringify(canonical(snapshot)) +
            '\n  stateVector: ' + JSON.stringify(stateVectorJson(document)) + ' pendingClean: ' + pendingClean
        }
      } else if (descriptor.kind === 'awareness') {
        const awareness = new awarenessProtocol.Awareness(new Y.Doc())
        awarenessProtocol.applyAwarenessUpdate(awareness, new Uint8Array(fs.readFileSync(path.join(fromDartDirectory, name + '.bin'))), 'dart')
        const state = awareness.getStates().get(descriptor.clientID)
        passed = sameJson(state ?? null, descriptor.state) && awareness.meta.get(descriptor.clientID).clock === descriptor.clock
        awareness.destroy()
      } else if (descriptor.kind === 'relative') {
        const document = new Y.Doc()
        Y.applyUpdate(document, new Uint8Array(fs.readFileSync(path.join(fromDartDirectory, descriptor.update))))
        passed = descriptor.positions.every(entry => {
          const fromJson = Y.createRelativePositionFromJSON(entry.json)
          const fromBinary = Y.decodeRelativePosition(new Uint8Array(Buffer.from(entry.hex, 'hex')))
          const absoluteJson = Y.createAbsolutePositionFromRelativePosition(fromJson, document)
          const absoluteBinary = Y.createAbsolutePositionFromRelativePosition(fromBinary, document)
          return absoluteJson !== null && absoluteBinary !== null && absoluteJson.index === entry.index && absoluteBinary.index === entry.index
        })
      } else {
        note = ' unknown kind ' + descriptor.kind
      }
      console.log((passed ? 'OK   ' : 'FAIL ') + name + note)
      allPassed = allPassed && passed
    } catch (error) {
      console.log('FAIL ' + name + ' ' + error.stack)
      allPassed = false
    }
  }
  return allPassed
}

const mode = process.argv[2] || 'all'
if (mode === 'all' || mode === 'generate') {
  fs.mkdirSync(fixturesDirectory, { recursive: true })
  generatePrimitives()
  buildCollaborativeDocument()
  buildMapArrayDocument()
  buildRelativePositions()
  buildTextOperations()
  buildAwareness()
  console.log('Fixtures written to ' + fixturesDirectory)
}
let exitCode = 0
if (mode === 'all' || mode === 'verify') {
  exitCode = verifyFromDart() ? 0 : 1
}
process.exit(exitCode)
