import { supabase } from '@/lib/supabase'

/** A file's path inside its bucket, from the public URL saved on a row; null for any other URL. */
export function storagePath(bucket: string, publicUrl: string | null | undefined): string | null {
  const marker = `/storage/v1/object/public/${bucket}/`
  const i = publicUrl?.indexOf(marker) ?? -1
  if (!publicUrl || i < 0) return null
  return decodeURIComponent(publicUrl.slice(i + marker.length).split('?')[0] ?? '') || null
}

/**
 * Deletes uploaded images no row uses any more. Call it after the row is saved, so a failure only leaves a
 * spare file behind. Storage deletes only what the person can also read (see the buckets' policies).
 */
export async function removePublicFiles(bucket: string, urls: (string | null | undefined)[]): Promise<void> {
  const paths = urls.map((u) => storagePath(bucket, u)).filter((p): p is string => !!p)
  if (paths.length) await supabase.storage.from(bucket).remove(paths)
}
