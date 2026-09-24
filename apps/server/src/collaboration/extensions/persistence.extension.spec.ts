import { PersistenceExtension } from './persistence.extension';

describe('PersistenceExtension shrink guard', () => {
  const makeExtension = (lastHistoryContent: unknown = null) => {
    const pageHistoryRepo = {
      findPageLastHistory: jest
        .fn()
        .mockResolvedValue(
          lastHistoryContent ? { content: lastHistoryContent } : undefined,
        ),
      saveHistory: jest.fn().mockResolvedValue(undefined),
    };
    const ext = new PersistenceExtension(
      {} as any,
      pageHistoryRepo as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
    );
    return { ext, pageHistoryRepo };
  };

  const page = (textLength: number) =>
    ({
      id: 'page-1',
      title: 'Doc',
      content: { type: 'doc', content: [{ type: 'paragraph' }] },
      textContent: 'x'.repeat(textLength),
    }) as any;

  const ctx = { user: { id: 'u1', email: 'u1@example.com' } } as any;
  const trx = {} as any;

  const run = (ext: PersistenceExtension, p: any, newText: string) =>
    (ext as any).snapshotIfLargeShrink(p, newText, ctx, trx);

  it('snapshots the previous version when a large page is wiped', async () => {
    const { ext, pageHistoryRepo } = makeExtension();
    const p = page(5000);
    await run(ext, p, '');
    expect(pageHistoryRepo.saveHistory).toHaveBeenCalledWith(p, { trx });
  });

  it('ignores normal edits', async () => {
    const { ext, pageHistoryRepo } = makeExtension();
    await run(ext, page(5000), 'x'.repeat(4000));
    expect(pageHistoryRepo.saveHistory).not.toHaveBeenCalled();
  });

  it('ignores small pages', async () => {
    const { ext, pageHistoryRepo } = makeExtension();
    await run(ext, page(500), '');
    expect(pageHistoryRepo.saveHistory).not.toHaveBeenCalled();
  });

  it('does not duplicate a snapshot that already exists', async () => {
    const p = page(5000);
    const { ext, pageHistoryRepo } = makeExtension(p.content);
    await run(ext, p, '');
    expect(pageHistoryRepo.saveHistory).not.toHaveBeenCalled();
  });
});
