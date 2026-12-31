// The download button names the system of the visitor. Unknown systems keep the general text.
const agent = navigator.userAgent;
// An iPad calls itself a Mac, but no Mac has a touch screen.
const system = /Android/.test(agent) ? 'android' : /iPhone|iPad/.test(agent) || (/Macintosh/.test(agent) && navigator.maxTouchPoints > 1) ? 'ios' : /Mobile/.test(agent) ? undefined
  : /Windows/.test(agent) ? 'windows' : /Macintosh/.test(agent) ? 'macos' : /FreeBSD/.test(agent) ? 'freebsd' : /Linux|X11/.test(agent) ? 'linux' : undefined;

if (system) {
  for (const link of document.querySelectorAll<HTMLAnchorElement>('[data-system-link]')) {
    const label = (JSON.parse(link.dataset['labels'] ?? '{}') as Record<string, string>)[system];
    // An older release has no file for this system.
    if (!label) continue;
    link.href += `#${system}`;
    link.querySelector('span')!.textContent = label;
  }
}
