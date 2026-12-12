import { beforeEach, describe, expect, it, vi } from 'vitest'

const remove = vi.fn().mockResolvedValue({ data: [], error: null })
const from = vi.fn((_bucket: string) => ({ remove }))
vi.mock('@/lib/supabase', () => ({ supabase: { storage: { from } } }))

const { removePublicFiles, storagePath } = await import('../publicFiles')
const base = 'https://x.supabase.co/storage/v1/object/public/'

describe('storagePath', () => {
  it('reads the path inside the bucket, without the query', () => {
    expect(storagePath('team-logos', `${base}team-logos/abc/logo-1.webp?v=2`)).toBe('abc/logo-1.webp')
    expect(storagePath('team-logos', `${base}team-logos/abc/my%20logo.png`)).toBe('abc/my logo.png')
  })
  it('ignores empty values, other buckets and other sites', () => {
    expect(storagePath('team-logos', null)).toBeNull()
    expect(storagePath('team-logos', `${base}map-media/abc/art-1.webp`)).toBeNull()
    expect(storagePath('team-logos', 'https://example.com/team-logos/abc/logo-1.webp')).toBeNull()
  })
})

describe('removePublicFiles', () => {
  beforeEach(() => vi.clearAllMocks())
  it('removes the files it can name', async () => {
    await removePublicFiles('team-logos', [`${base}team-logos/abc/logo-1.webp`, null, `${base}team-logos/abc/banner-1.webp`])
    expect(from).toHaveBeenCalledWith('team-logos')
    expect(remove).toHaveBeenCalledWith(['abc/logo-1.webp', 'abc/banner-1.webp'])
  })
  it('asks for nothing when there was no old file', async () => {
    await removePublicFiles('team-logos', [null, 'https://example.com/a.png'])
    expect(remove).not.toHaveBeenCalled()
  })
})
