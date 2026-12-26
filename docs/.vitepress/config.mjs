import { defineConfig } from 'vitepress'

// 官方站点与仓库地址：全站硬编码，避免 fork / 镜像在搜索里被误认为官方
const SITE_URL = 'https://qcxs.github.io/study_app/'
const REPO_URL = 'https://github.com/qcxs/study_app'
const SITE_NAME = 'study_app · 学习通第三方客户端'
const SITE_DESC = 'study_app：用 Flutter 从零实现的学习通第三方客户端（Android + Windows）。正向自写方案、已实现功能、技术架构、构建运行与已知限制。'

export default defineConfig({
    title: SITE_NAME,
    description: SITE_DESC,
    lang: 'zh-CN',
    base: '/study_app/',
    lastUpdated: true,
    sitemap: {
        hostname: SITE_URL
    },

    themeConfig: {
        logo: false,

        nav: [
            { text: '首页', link: '/' },
            { text: '正向方案', link: '/forward' },
            { text: '功能总览', link: '/features' },
            { text: '技术架构', link: '/architecture' },
            { text: '构建运行', link: '/build' },
            { text: '常见问题', link: '/faq' }
        ],

        sidebar: [
            {
                text: '开始',
                collapsed: false,
                items: [
                    { text: '首页', link: '/' },
                    { text: '正向方案：自己写一个客户端', link: '/forward' },
                    { text: '功能总览', link: '/features' }
                ]
            },
            {
                text: '深入',
                collapsed: false,
                items: [
                    { text: '技术架构', link: '/architecture' },
                    { text: '登录与多账号', link: '/account' },
                    { text: '课程与学习', link: '/courses' },
                    { text: '考试与签到', link: '/exam-signin' },
                    { text: '控制台与调试', link: '/console-debug' }
                ]
            },
            {
                text: '使用',
                collapsed: false,
                items: [
                    { text: '构建与运行', link: '/build' },
                    { text: '常见问题与已知限制', link: '/faq' }
                ]
            }
        ],

        prevNext: true,
        docFooter: {
            prev: '上一篇',
            next: '下一篇'
        },

        socialLinks: [
            { icon: 'github', link: REPO_URL }
        ],

        footer: {
            message: '仅供学习交流，请勿用于违法用途 · 官方仓库：<a href="' + REPO_URL + '" rel="noopener">qcxs/study_app</a>',
            copyright: 'GPL-3.0 License'
        },

        search: {
            provider: 'local'
        },

        outline: {
            level: [2, 3]
        },

        lastUpdatedText: '最后更新'
    },

    head: [
        ['meta', { name: 'theme-color', content: '#3eaf7c' }],
        ['meta', { name: 'author', content: 'qcxs' }],
        ['meta', {
            name: 'keywords',
            content: 'study_app,学习通客户端,学习通第三方客户端,Flutter,正向实践,Android,Windows,超星学习通,非官方客户端'
        }],
        ['meta', { property: 'og:site_name', content: SITE_NAME }],
        ['meta', { property: 'og:type', content: 'website' }],
        ['script', { type: 'application/ld+json' }, JSON.stringify({
            '@context': 'https://schema.org',
            '@type': 'WebSite',
            name: SITE_NAME,
            description: SITE_DESC,
            url: SITE_URL,
            inLanguage: 'zh-CN',
            author: { '@type': 'Person', name: 'qcxs', url: REPO_URL },
            sameAs: [REPO_URL]
        })]
    ],

    transformHead({ pageData }) {
        const rel = pageData.relativePath
            .replace(/index\.md$/, '')
            .replace(/\.md$/, '.html')
        const url = new URL(rel, SITE_URL).href
        const desc = pageData.frontmatter.description || SITE_DESC
        return [
            ['link', { rel: 'canonical', href: url }],
            ['meta', { property: 'og:url', content: url }],
            ['meta', { property: 'og:title', content: pageData.title || SITE_NAME }],
            ['meta', { property: 'og:description', content: desc }],
            ['meta', { property: 'og:locale', content: 'zh_CN' }]
        ]
    }
})
