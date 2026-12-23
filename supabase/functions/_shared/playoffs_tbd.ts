/**
 * True while the running season's playoffs aren't decided (rule 5.8): the bot says TBD instead of a
 * format, a date or who's in. The site's switch is `site.playoffsTbd` (apps/web/src/config/site.ts);
 * change both together with the rulebook.
 */
export const PLAYOFFS_TBD: boolean = true
