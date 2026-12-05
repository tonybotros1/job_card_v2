// Copies photos that are still at their old address onto this server and makes
// their view copy and thumbnail.
//
//   node dist/scripts/fetch-legacy-photos.js --since 2026-06-05 [--until 2026-12-31] [--concurrency 8]
//
// Only cards received in the given period are handled. Run it again to resume:
// photos already copied are skipped. Signatures are copied for every card.
import { closeDb, connectDb } from '../src/db.js';
import { copyLegacyPhotos, copyLegacySignatures } from '../src/legacy/photos.js';

function option(name: string): string | undefined {
  const index = process.argv.indexOf(`--${name}`);
  return index > 0 ? process.argv[index + 1] : undefined;
}

const since = new Date(option('since') ?? '');
const until = option('until') ? new Date(option('until')!) : new Date(8.64e15);
const concurrency = Number(option('concurrency') ?? 8);
if (Number.isNaN(since.getTime())) {
  console.error('Usage: fetch-legacy-photos --since YYYY-MM-DD [--until YYYY-MM-DD] [--concurrency N]');
  process.exit(1);
}

await connectDb();

const signatures = await copyLegacySignatures({}, concurrency);
console.log(`Signatures: ${signatures.copied} copied, ${signatures.failed} failed`);

const started = Date.now();
console.log(`Copying the photos of cards received ${since.toISOString().slice(0, 10)} and later…`);
const result = await copyLegacyPhotos(
  { createdAt: { $gte: since, $lt: until } },
  {
    concurrency,
    progress: (done, total, soFar) => {
      const seconds = Math.max((Date.now() - started) / 1000, 1);
      const left = (total - done) / Math.max(done / seconds, 0.01) / 60;
      console.log(
        `  ${done}/${total}  ${(soFar.bytes / 1e9).toFixed(1)} GB  ${(soFar.bytes / 1e6 / seconds).toFixed(1)} MB/s  ` +
          `failed ${soFar.failed}  missing ${soFar.missing}  about ${Math.round(left)} min left`,
      );
    },
  },
);
console.log(
  `Finished in ${Math.round((Date.now() - started) / 60000)} min: ${result.copied} of ${result.total} copied, ` +
    `${result.failed} failed, ${result.missing} no longer exist`,
);
await closeDb();
