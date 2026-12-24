// @ts-check
import { defineConfig, fontProviders } from 'astro/config';
import sitemap from '@astrojs/sitemap';

export default defineConfig({
  site: 'https://driveprep.shaked.co',
  integrations: [sitemap()],
  fonts: [{
    provider: fontProviders.local(),
    name: 'Archivo',
    cssVariable: '--type',
    // Until Archivo is there, Arial is shown at Archivo's proportions, so the text doesn't jump.
    fallbacks: ['Arial', 'sans-serif'],
    options: {
      variants: [{ src: ['./src/fonts/Archivo.woff2'], weight: '100 900', stretch: '62% 125%', style: 'normal', display: 'swap' }],
    },
  }],
});
