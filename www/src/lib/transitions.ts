/** Pages fade into each other. Browsers only do that when they know this rule before they draw the new page, so it stands in the page and not in the style sheet. */
export const transitions = '@media (prefers-reduced-motion: no-preference) { @view-transition { navigation: auto; } }';
