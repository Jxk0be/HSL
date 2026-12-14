import { describe, expect, it } from 'vitest'
import { findFace, indexFaces } from '../eightsFaces'

const p = (id: string, activisionId: string | null, discordUsername: string | null) => ({ id, activisionId, discordUsername, avatarUrl: null, callingCard: null })

describe('8s faces', () => {
  const faces = indexFaces([p('a', 'face#2321639', 'Face'), p('b', 'Glare#1', 'glare'), p('c', 'Glare#2', 'Glare'), p('d', null, 'Moth'), p('e', 'Moth', null)])
  it('finds players by Activision ID or Discord name, ignoring case', () => {
    expect(findFace(faces, 'FACE#2321639')?.id).toBe('a')
    expect(findFace(faces, 'face')?.id).toBe('a')
    expect(findFace(faces, 'nobody')).toBeNull()
  })
  it('never guesses between two players with one name', () => {
    expect(findFace(faces, 'Glare')).toBeNull()
    expect(findFace(faces, 'glare#2')?.id).toBe('c')
    expect(findFace(faces, 'moth')?.id).toBe('e')
  })
})
