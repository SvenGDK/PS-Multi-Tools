// The download button names the system of the visitor. Phones and unknown systems keep the general text.
const agent = navigator.userAgent;
const system = /Android|iPhone|iPad|Mobile/.test(agent) || (/Macintosh/.test(agent) && navigator.maxTouchPoints > 1) ? undefined
  : /Windows/.test(agent) ? 'windows' : /Macintosh/.test(agent) ? 'macos' : /FreeBSD/.test(agent) ? 'freebsd' : /Linux|X11/.test(agent) ? 'linux' : undefined;

if (system) {
  for (const link of document.querySelectorAll<HTMLAnchorElement>('[data-system-link]')) {
    link.href += `#${system}`;
    const label = (JSON.parse(link.dataset['labels'] ?? '{}') as Record<string, string>)[system];
    if (label) link.querySelector('span')!.textContent = label;
  }
}
