/**
 * The videos on /guides: file name, title card, and the scenes with the step number each starts at.
 * `fixed`: every scene is one step. `poster` = the scene whose last frame is the preview picture (the first after the title unless set).
 * Titles, texts and written steps on the page are in apps/web/src/content/guides.ts.
 */
export const guides = {
  'create-a-team': {
    title: [['How to', 'create', 'a team'], 'For captains'],
    scenes: [['openMyTeam', 1], ['createTeam', 2], ['invitePlayers', 4], ['apply', 5], ['approved']],
    end: ['Build your roster', 'Captained a team last season? Bring it back from My Team.'],
  },
  'find-a-team': {
    title: [['How to', 'find', 'a team'], 'For players without a team'],
    scenes: [['profile', 1], ['lfg', 2], ['lfgDiscord', 2], ['recruiting', 3], ['inviteDm', 4], ['inviteSite', 4]],
    end: ['See you in the league', 'You can be on one team each season.'],
  },
  'match-week': {
    title: [['How to', 'play your', 'match'], 'The whole match week in one video'],
    fixed: true,
    scenes: [['propose', 1], ['acceptTime', 1], ['checkin', 2], ['vetoTurns', 3], ['vetoDone', 3], ['report', 4], ['confirmed']],
    end: ['See you on match day', 'Every step has its own guide on the website.'],
  },
  'set-a-match-time': {
    title: [['How to set', 'a match time'], 'For captains, co-captains and managers'],
    scenes: [['poll', 1], ['propose', 2], ['scheduleCommand', 2], ['acceptTime', 3], ['deadline', 4]],
    end: ['Need to move it?', 'Propose a new time before Wednesday, 5 PM ET. The other team has to accept it.'],
  },
  'check-in': {
    title: [['How to', 'check in'], 'For every player'],
    scenes: [['checkin', 1], ['checkinSite', 1], ['cantPlay', 2], ['checkinReminder', 3]],
    end: ['Be there on time', 'New match time? Everyone checks in again.'],
  },
  'map-veto': {
    title: [['The', 'map veto'], 'For captains, co-captains and managers'],
    scenes: [['vetoStart', 1], ['vetoTurns', 2], ['vetoSide', 3], ['vetoDiscord', 3], ['vetoCutoff', 4], ['vetoDone', 5]],
    end: ['Know your maps', 'The map pool for each mode is on the Maps page.'],
  },
  'report-scores': {
    title: [['How to', 'report', 'scores'], 'For captains, co-captains and managers'],
    scenes: [['report', 1], ['reportDiscord', 5], ['confirmed'], ['mismatch', '!'], ['lone', '!']],
    end: ['Good game', 'Casters add player stats. You only report the map scores.'],
  },
  'no-shows-and-disputes': {
    title: [['No-shows', 'and disputes'], 'When something goes wrong'],
    scenes: [['noShow', 1], ['noShowSite', 1], ['dispute', 2], ['disputeDiscord', 5]],
    end: ['Keep your proof', 'Record your matches: clips and screenshots settle disputes.'],
  },
}
