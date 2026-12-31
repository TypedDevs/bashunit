// https://vitepress.dev/guide/custom-theme
import { h } from 'vue'
import type { Theme } from 'vitepress'
import DefaultTheme from 'vitepress/theme-without-fonts'
import './style.css'
import Footer from './Footer.vue'

declare module 'vue' {
  interface ComponentCustomProperties {
    $formatDate: (date: string) => string
  }
}

export default {
  extends: DefaultTheme,
  Layout: () => {
    return h(DefaultTheme.Layout, null, {
      // https://vitepress.dev/guide/extending-default-theme#layout-slots
      'layout-bottom': () => h(Footer),
    })
  },
  enhanceApp({ app, router, siteData }) {
    app.config.globalProperties.$formatDate = (date: string) => {
      return new Intl.DateTimeFormat('en-US', { dateStyle: 'full' }).format(new Date(date))
    }
  }
} satisfies Theme
