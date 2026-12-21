import { defineConfig } from 'vitepress';

export default defineConfig({
  lang: 'en-US',
  title: 'back9',
  description:
    'Plan 9-style remote compute, /nix/store injection, and /net borrowing — static zero-dependency tools written in Tektite',
  head: [
    ['link', { rel: 'icon', type: 'image/svg+xml', href: '/back9.svg' }],
    ['link', { rel: 'apple-touch-icon', href: '/back9.png' }],
    ['meta', { property: 'og:image', content: 'https://back9.gemologic.dev/back9.png' }],
  ],
  themeConfig: {
    logo: '/back9.svg',
    nav: [
      { text: 'Home', link: '/' },
      { text: 'Getting Started', link: '/getting-started' },
      { text: 'Use Cases', link: '/use-cases' },
      { text: 'Tools', link: '/fore' },
      { text: 'Architecture', link: '/architecture' },
      { text: 'Verification', link: '/VERIFICATION' },
      { text: 'Changelog', link: 'https://github.com/jpetrucciani/back9/blob/main/CHANGELOG.md' },
    ],
    sidebar: [
      {
        text: 'Introduction',
        items: [
          { text: 'Getting Started', link: '/getting-started' },
          { text: 'Use Cases & Workflows', link: '/use-cases' },
          { text: 'Architecture', link: '/architecture' },
        ],
      },
      {
        text: 'Tools',
        items: [
          { text: 'fore — Remote Compute', link: '/fore' },
          { text: 'wedge — /nix/store Injection', link: '/wedge' },
          { text: 'hook — Remote /net Borrowing', link: '/hook' },
          { text: 'chip — Remote FS Mount', link: '/chip' },
          { text: 'slice — Inbound Intercept & Mirror', link: '/slice' },
          { text: 'fairway — Plan 9 /k8s FUSE Tree', link: '/fairway' },
          { text: 'scramble — Multi-Pod Fan-Out', link: '/scramble' },
          { text: 'back9-stub — Remote Sidecar', link: '/back9-stub' },
        ],
      },
      {
        text: 'Internals & Assurance',
        items: [
          { text: 'Formal Verification (TLA+)', link: '/VERIFICATION' },
        ],
      },
    ],
    socialLinks: [
      { icon: 'github', link: 'https://github.com/jpetrucciani/back9' },
    ],
    search: {
      provider: 'local',
    },
    editLink: {
      pattern: 'https://github.com/jpetrucciani/back9/edit/main/docs/:path',
      text: 'Edit this page on GitHub',
    },
  },
  markdown: {
    config: (md) => {
      const defaultRender =
        md.renderer.rules.link_open ||
        ((tokens, idx, options, _env, self) => self.renderToken(tokens, idx, options));
      md.renderer.rules.link_open = (tokens, idx, options, env, self) => {
        const hrefIdx = tokens[idx].attrIndex('href');
        if (hrefIdx >= 0) {
          const href = tokens[idx].attrs?.[hrefIdx]?.[1];
          if (href && href.startsWith('../')) {
            const rel = href.replace(/^\.\.\//, '');
            tokens[idx].attrs![hrefIdx][1] =
              `https://github.com/jpetrucciani/back9/blob/main/${rel}`;
          }
        }
        return defaultRender(tokens, idx, options, env, self);
      };
    },
  },
  cleanUrls: true,
  sitemap: {
    hostname: 'https://back9.gemologic.dev',
    lastmodDateOnly: false,
  },
});
