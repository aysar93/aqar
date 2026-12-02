const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');

const source = fs.readFileSync(
  path.resolve(__dirname, '../../functions/chat_functions.js'),
  'utf8',
);
const start = source.indexOf('async function removeAttachments(');
const end = source.indexOf('exports.deleteChatMessage', start);
if (start === -1 || end === -1) {
  throw new Error('Could not locate removeAttachments in functions/chat_functions.js');
}
const snippet = `${source.slice(start, end)}\nretention = removeAttachments;`;

async function runRetentionIsolationChecks() {
  const ctx = {
    bookingStorageBucket: () => {
      throw new Error('Unexpected physical delete');
    },
    getStorage: () => {
      throw new Error('Unexpected physical delete');
    },
    getFirestore: () => {
      throw new Error('Unexpected reference assumption');
    },
  };
  vm.runInNewContext(snippet, ctx);

  const privateImage = `uploads/private/chat_images/c/u/${'a'.repeat(32)}.jpg`;
  const privateAudio = `uploads/private/chat_audio/c/u/${'b'.repeat(32)}.m4a`;
  const protectedCases = [
    ['uploads/private/chat_images/c/u/a.png'],
    [privateImage],
    [privateAudio],
    ['gs://unexpected/archive'],
    ['staging/private/archive'],
    ['chat_images/other-chat/u/123.jpg'],
    ['chat_images/c/../other/123.jpg'],
    [],
  ];

  for (const paths of protectedCases) {
    const result = await ctx.retention('c', paths);
    assert.equal(result.retained, true);
    assert.equal(result.deleted, 0);
    assert.deepEqual([...result.retainedPaths], paths);
  }
}

async function runFullReferenceAndMixedCleanupChecks() {
  const deletedFiles = [];
  const legacyAudio = 'chat_audio/c/u/123.m4a';
  const legacyImage = 'chat_images/c/u/124.jpg';
  const missingImage = 'chat_images/c/u/125.png';
  const privateAudio = `uploads/private/chat_audio/c/u/${'c'.repeat(32)}.m4a`;

  const docsByPath = new Map([
    [
      legacyAudio,
      [
        ...Array.from({ length: 6 }, () => ({ data: () => ({ deletedAt: 1000 }) })),
        { data: () => ({ senderType: 'user' }) },
      ],
    ],
    [legacyImage, [{ data: () => ({ deletedAt: 2000 }) }]],
    [missingImage, []],
  ]);

  const ctx = {
    bookingStorageBucket: () => ({
      file: (targetPath) => ({
        delete: async (options) => {
          assert.equal(options?.ignoreNotFound, true);
          if (targetPath === missingImage) {
            const err = new Error('Not found');
            err.code = 404;
            throw err;
          }
          deletedFiles.push(targetPath);
        },
      }),
    }),
    getFirestore: () => ({
      collection: (name) => {
        assert.equal(name, 'chats');
        return {
          doc: (chatId) => ({
            collection: (sub) => {
              assert.equal(chatId, 'c');
              assert.equal(sub, 'messages');
              return {
                where: (field, op, value) => {
                  assert.equal(op, '==');
                  if (value === privateAudio) {
                    throw new Error('Private broker media must stay isolated from chat message reference sweeps');
                  }
                  return {
                    limit: () => {
                      throw new Error('Incomplete limit() check is forbidden for reference safety');
                    },
                    get: async () => ({
                      docs: field === 'audioPath' && value === legacyAudio
                        ? docsByPath.get(legacyAudio)
                        : field === 'imagePath' && docsByPath.has(value)
                          ? docsByPath.get(value)
                          : [],
                    }),
                  };
                },
              };
            },
          }),
        };
      },
    }),
  };
  vm.runInNewContext(snippet, ctx);

  // 1) A 7th live message after 6 tombstones must preserve the file.
  const referenced = await ctx.retention('c', [legacyAudio]);
  assert.equal(referenced.retained, true);
  assert.equal(referenced.deleted, 0);
  assert.deepEqual([...referenced.retainedPaths], [legacyAudio]);
  assert.deepEqual([...deletedFiles], []);

  // 2) Mixed private broker path + unreferenced legacy image: retain private, clean only legacy image.
  const mixed = await ctx.retention('c', [privateAudio, legacyImage]);
  assert.equal(mixed.retained, true);
  assert.equal(mixed.deleted, 1);
  assert.deepEqual([...mixed.retainedPaths], [privateAudio]);
  assert.deepEqual([...deletedFiles], [legacyImage]);

  // 3) Missing storage file must not throw during cleanup/retry.
  const missing = await ctx.retention('c', [missingImage]);
  assert.equal(missing.retained, false);
  assert.equal(missing.deleted, 0);
}

(async () => {
  await runRetentionIsolationChecks();
  await runFullReferenceAndMixedCleanupChecks();
  console.log('Backend chat retention and attachment lifecycle checks passed');
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
