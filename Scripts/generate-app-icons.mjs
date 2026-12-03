#!/usr/bin/env node
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const projectRoot = path.resolve(__dirname, '..');
const assetsRoot = path.join(projectRoot, 'SubStoreMac', 'Resources', 'Assets.xcassets');
const previewsRoot = path.join(assetsRoot, 'AppIconPreviews');

const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const MAGICK = '/opt/homebrew/bin/magick';

// 1:1 源自 Sub-Store-Front-End/public/favicon.svg（108x108 原版正对称路径）
// 实测原版 AppIcon-1024.png 标志净占比 60.8%，四边留白 19.53%（bbox: 200..824）。
// 108 坐标系中四叶净宽 65.5 -> 65.5 / 108 = 60.65%，scale = 1024 / 108 * factor。
function knotGroup(scaleFactor = 1.0, attrs = '') {
  const s = (1024 / 108) * scaleFactor;
  return `
  <g transform="translate(512,512) scale(${s.toFixed(4)}) translate(-54,-54)" fill-rule="nonzero" ${attrs}>
    <path d="M57.7183124,39.2119247 C61.1183124,28.9119247 51.2183124,18.6119247 40.9183124,21.7119247 C38.3183124,22.5119247 34.5183124,25.5119247 29.1183124,30.9119247 L21.2183124,38.9119247 L23.4183124,41.1119247 L25.6183124,43.3119247 L33.4183124,35.6119247 C39.8183124,29.2119247 41.7183124,27.9119247 44.4183124,27.9119247 C51.6183124,27.9119247 54.1183124,36.1119247 48.6183124,41.4119247 L45.6183124,44.3119247 L47.8183124,46.6119247 L50.0183124,48.9119247 L53.3183124,45.7119247 C55.1183124,44.0119247 57.1183124,41.0119247 57.7183124,39.2119247 Z" transform="translate(39.809156, 35.031598) scale(-1, 1) translate(-39.809156, -35.031598)"/>
    <path d="M31,79.0608814 C27.5,75.0608814 27.1,70.6608814 30,67.7608814 C33.1,64.6608814 38,65.1608814 41.5,68.7608814 L44.4,71.7608814 L46.7,69.5608814 L49,67.3608814 L45.8,64.0608814 C39.6,57.6608814 31.5,57.2608814 25.6,63.2608814 C19.6,69.1608814 19.9,76.8608814 26.3,83.4608814 L29.4,86.7608814 L31.7,84.5608814 L33.9,82.4608814 L31,79.0608814 Z" transform="translate(35.146221, 72.880441) scale(-1, 1) rotate(-180) translate(-35.146221, -72.880441)"/>
    <path d="M68.7075588,41.2119247 C65.2075588,37.2119247 64.8075588,32.8119247 67.7075588,29.9119247 C70.8075588,26.8119247 75.7075588,27.3119247 79.2075588,30.9119247 L82.1075588,33.9119247 L84.4075588,31.7119247 L86.7075588,29.5119247 L83.5075588,26.2119247 C77.3075588,19.8119247 69.2075588,19.4119247 63.3075588,25.4119247 C57.3075588,31.3119247 57.6075588,39.0119247 64.0075588,45.6119247 L67.1075588,48.9119247 L69.4075588,46.7119247 L71.6075588,44.6119247 L68.7075588,41.2119247 Z" transform="translate(72.853779, 35.031484) scale(-1, 1) translate(-72.853779, -35.031484)"/>
    <path d="M86.1,77.0606524 C89.5,66.7606524 79.6,56.4606524 69.3,59.5606524 C66.7,60.3606524 62.9,63.3606524 57.5,68.7606524 L49.6,76.7606524 L51.8,78.9606524 L54,81.1606524 L61.8,73.4606524 C68.2,67.0606524 70.1,65.7606524 72.8,65.7606524 C80,65.7606524 82.5,73.9606524 77,79.2606524 L74,82.1606524 L76.2,84.4606524 L78.4,86.7606524 L81.7,83.5606524 C83.5,81.8606524 85.5,78.8606524 86.1,77.0606524 Z" transform="translate(68.190844, 72.880326) scale(-1, 1) rotate(-180) translate(-68.190844, -72.880326)"/>
  </g>`;
}

function bracketsGroup(scaleFactor = 1.0, attrs = '') {
  const s = (1024 / 108) * scaleFactor;
  return `
  <g transform="translate(512,512) scale(${s.toFixed(4)}) translate(-54,-54)" fill-rule="nonzero" ${attrs}>
    <path d="M49.4,60.392072 L43.6,54.5 L46.5,51.5 L49.4,48.5 L47.2,46.3 L45,44 L39.8,49.3 L34.5,54.5 L39.5,59.5 C42.2,62.2 44.7,64.5 45.1,64.5 C45.3,64.5 46.7333333,63.1306907 49.4,60.392072 Z" transform="translate(41.95, 54.25) scale(-1, 1) rotate(-180) translate(-41.95, -54.25)"/>
    <path d="M73.3,60.392072 L67.5,54.5 L70.4,51.5 L73.3,48.5 L71.1,46.3 L68.9,44 L63.7,49.3 L58.4,54.5 L63.4,59.5 C66.1,62.2 68.6,64.5 69,64.5 C69.2,64.5 70.6333333,63.1306907 73.3,60.392072 Z" transform="translate(65.85, 54.25) rotate(-180) translate(-65.85, -54.25)"/>
  </g>`;
}

function waxBlobPath(cx, cy, baseR) {
  const steps = 96;
  const pts = [];
  for (let i = 0; i < steps; i++) {
    const a = (i / steps) * Math.PI * 2;
    const r = baseR + 14 * Math.sin(a * 7) + 8 * Math.sin(a * 13 + 1.3);
    pts.push(`${(cx + Math.cos(a) * r).toFixed(1)},${(cy + Math.sin(a) * r).toFixed(1)}`);
  }
  return `M ${pts[0]} L ${pts.slice(1).join(' L ')} Z`;
}

const VARIANTS = [
  {
    id: 'minimalLight',
    iconSet: 'AppIconMinimalLight',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="#FCF9F2"/>
            <stop offset="100%" stop-color="#EFECE4"/>
          </linearGradient>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        ${knotGroup(1.0, 'fill="#18191D"')}
        ${bracketsGroup(1.0, 'fill="#007AFF"')}
      </svg>`
  },
  {
    id: 'glassSunset',
    iconSet: 'AppIconGlassSunset',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="0.85" y2="1">
            <stop offset="0%" stop-color="#93C5FD"/>
            <stop offset="52%" stop-color="#D8B4FE"/>
            <stop offset="100%" stop-color="#F9B8D0"/>
          </linearGradient>
          <filter id="sh" x="-20%" y="-20%" width="140%" height="140%">
            <feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#4338CA" flood-opacity="0.22"/>
          </filter>
          <filter id="blurOrb" x="-40%" y="-40%" width="180%" height="180%">
            <feGaussianBlur stdDeviation="46"/>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <circle cx="780" cy="230" r="240" fill="#FFE49E" opacity="0.62" filter="url(#blurOrb)"/>
        <circle cx="220" cy="810" r="240" fill="#7DD3FC" opacity="0.48" filter="url(#blurOrb)"/>
        <g filter="url(#sh)">
          ${knotGroup(1.0, 'fill="rgba(255,255,255,0.68)" stroke="rgba(255,255,255,0.96)" stroke-width="0.65"')}
        </g>
        ${bracketsGroup(1.0, 'fill="#283354" fill-opacity="0.88"')}
      </svg>`
  },
  {
    id: 'liquidChrome',
    iconSet: 'AppIconLiquidChrome',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <radialGradient id="bg" cx="50%" cy="42%" r="72%">
            <stop offset="0%" stop-color="#222530"/>
            <stop offset="100%" stop-color="#07080B"/>
          </radialGradient>
          <linearGradient id="irid" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#DFF4FF"/>
            <stop offset="22%" stop-color="#FBCFE8"/>
            <stop offset="48%" stop-color="#A7F3D0"/>
            <stop offset="74%" stop-color="#C7D2FE"/>
            <stop offset="100%" stop-color="#FEF3C7"/>
          </linearGradient>
          <linearGradient id="spec" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.95"/>
            <stop offset="48%" stop-color="#FFFFFF" stop-opacity="0.12"/>
            <stop offset="100%" stop-color="#94A3B8" stop-opacity="0.55"/>
          </linearGradient>
          <filter id="glow" x="-25%" y="-25%" width="150%" height="150%">
            <feDropShadow dx="0" dy="14" stdDeviation="24" flood-color="#A5F3FC" flood-opacity="0.34"/>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <g filter="url(#glow)">
          ${knotGroup(1.0, 'fill="url(#irid)" stroke="url(#spec)" stroke-width="0.72"')}
          ${bracketsGroup(1.0, 'fill="url(#irid)" stroke="#FFFFFF" stroke-width="0.45"')}
        </g>
      </svg>`
  },
  {
    id: 'blueprint',
    iconSet: 'AppIconBlueprint',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#0D57B5"/>
            <stop offset="100%" stop-color="#083B82"/>
          </linearGradient>
          <pattern id="grid" width="64" height="64" patternUnits="userSpaceOnUse">
            <path d="M 64 0 L 0 0 0 64" fill="none" stroke="#FFFFFF" stroke-opacity="0.16" stroke-width="2"/>
          </pattern>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <rect width="1024" height="1024" fill="url(#grid)"/>
        <rect x="96" y="96" width="832" height="832" rx="18" fill="none" stroke="#93C5FD" stroke-opacity="0.55" stroke-width="4" stroke-dasharray="16 12"/>
        <line x1="128" y1="512" x2="896" y2="512" stroke="#7DD3FC" stroke-opacity="0.36" stroke-width="2.5" stroke-dasharray="10 10"/>
        <line x1="512" y1="128" x2="512" y2="896" stroke="#7DD3FC" stroke-opacity="0.36" stroke-width="2.5" stroke-dasharray="10 10"/>
        ${knotGroup(0.92, 'fill="rgba(56,189,248,0.24)" stroke="#FFFFFF" stroke-width="0.95" stroke-linejoin="round"')}
        ${bracketsGroup(0.92, 'fill="rgba(255,255,255,0.22)" stroke="#FFFFFF" stroke-width="0.88"')}
        <g fill="#7DD3FC">
          <circle cx="226" cy="226" r="10"/><circle cx="798" cy="226" r="10"/>
          <circle cx="226" cy="798" r="10"/><circle cx="798" cy="798" r="10"/>
        </g>
      </svg>`
  },
  {
    id: 'fluted',
    iconSet: 'AppIconFluted',
    svg: () => {
      const stripW = 64;
      let defs = '';
      let content = '';
      for (let i = 0, x = 0; x < 1024; i++, x += stripW) {
        const dx = i % 2 === 0 ? 10 : -10;
        defs += `<clipPath id="clip_${i}"><rect x="${x}" y="0" width="${stripW}" height="1024"/></clipPath>`;
        content += `
          <g clip-path="url(#clip_${i})">
            <g transform="translate(${dx},0)">
              ${knotGroup(1.0, 'fill="#142223" opacity="0.93"')}
              ${bracketsGroup(1.0, 'fill="#F0FDFA"')}
            </g>
            <rect x="${x}" y="0" width="${stripW}" height="1024" fill="url(#rib)"/>
          </g>`;
      }
      return `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="#A6E3D6"/>
            <stop offset="100%" stop-color="#489EAA"/>
          </linearGradient>
          <linearGradient id="rib" x1="0" y1="0" x2="1" y2="0">
            <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.32"/>
            <stop offset="48%" stop-color="#FFFFFF" stop-opacity="0.03"/>
            <stop offset="100%" stop-color="#000000" stop-opacity="0.14"/>
          </linearGradient>
          ${defs}
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        ${content}
      </svg>`;
    }
  },
  {
    id: 'neon',
    iconSet: 'AppIconNeon',
    svg: () => {
      let bricks = '';
      for (let y = 128; y < 1024; y += 128) {
        bricks += `<line x1="0" y1="${y}" x2="1024" y2="${y}" stroke="#FFFFFF" stroke-opacity="0.045" stroke-width="3"/>`;
      }
      return `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="#191326"/>
            <stop offset="100%" stop-color="#09070F"/>
          </linearGradient>
          <filter id="gn" x="-30%" y="-30%" width="160%" height="160%">
            <feGaussianBlur stdDeviation="16" result="b"/>
            <feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        ${bricks}
        <g filter="url(#gn)">
          ${knotGroup(1.0, 'fill="rgba(56,242,255,0.12)" stroke="#38F2FF" stroke-width="1.35"')}
          ${knotGroup(1.0, 'fill="none" stroke="#E8FEFF" stroke-width="0.45"')}
          ${bracketsGroup(1.0, 'fill="rgba(255,82,173,0.18)" stroke="#FF52AD" stroke-width="1.25"')}
          ${bracketsGroup(1.0, 'fill="none" stroke="#FFD6EC" stroke-width="0.4"')}
        </g>
      </svg>`;
    }
  },
  {
    id: 'terminal',
    iconSet: 'AppIconTerminal',
    svg: () => {
      let scan = '';
      for (let y = 8; y < 1024; y += 16) {
        scan += `<rect x="0" y="${y}" width="1024" height="5" fill="#000000" opacity="0.28"/>`;
      }
      return `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <radialGradient id="bg" cx="50%" cy="46%" r="65%">
            <stop offset="0%" stop-color="#0E2514"/>
            <stop offset="65%" stop-color="#050C07"/>
            <stop offset="100%" stop-color="#020402"/>
          </radialGradient>
          <radialGradient id="sheen" cx="40%" cy="22%" r="48%">
            <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.08"/>
            <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0"/>
          </radialGradient>
          <filter id="gl" x="-25%" y="-25%" width="150%" height="150%">
            <feGaussianBlur stdDeviation="12" result="b"/>
            <feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <ellipse cx="420" cy="230" rx="320" ry="150" fill="url(#sheen)"/>
        <g filter="url(#gl)">
          ${knotGroup(0.95, 'fill="#3DFF7A"')}
          ${bracketsGroup(0.95, 'fill="#C2FFD8"')}
          <path d="M 190 830 L 236 862 L 190 894" fill="none" stroke="#3DFF7A" stroke-width="18" stroke-linecap="square" stroke-linejoin="miter"/>
          <rect x="262" y="876" width="66" height="20" fill="#3DFF7A"/>
        </g>
        ${scan}
        <rect x="44" y="44" width="936" height="936" rx="164" fill="none" stroke="#3DFF7A" stroke-opacity="0.22" stroke-width="6"/>
      </svg>`;
    }
  },
  {
    id: 'pixel',
    iconSet: 'AppIconPixel',
    svg: () => {
      // 16×16 栅格内四象限严格对称的像素四叶结，落在 (208, 208)..(816, 816)，净占比 59.4%，四边留白 20.3%（完美对齐原版留白）
      const mirrorAll = (pts) => {
        const set = new Set();
        pts.forEach(([x, y]) => {
          [[x, y], [15 - x, y], [x, 15 - y], [15 - x, 15 - y]].forEach(([mx, my]) => set.add(`${mx},${my}`));
        });
        return Array.from(set).map(s => s.split(',').map(Number));
      };
      const kPts = mirrorAll([
        [3, 1], [4, 1], [5, 1],
        [2, 2], [6, 2],
        [1, 3], [7, 3],
        [1, 4], [2, 5], [3, 6],
        [1, 5]
      ]);
      // 16×16 栅格内四象限严格对称的像素四叶结（2 格宽实心粗笔画感，与中心 <> 保持清晰 1 格间隔）
      const kPtsClean = mirrorAll([
        [2, 0], [3, 0], [4, 0], [5, 0],
        [1, 1], [2, 1], [5, 1], [6, 1],
        [0, 2], [1, 2], [6, 2], [7, 2],
        [0, 3], [1, 3],
        [0, 4], [1, 4],
        [0, 5], [1, 5], [2, 5],
        [1, 6], [2, 6]
      ]);
      const bPts = [
        [6, 5], [5, 6], [4, 7], [4, 8], [5, 9], [6, 10],
        [6, 6], [5, 7], [5, 8], [6, 9],
        [9, 5], [10, 6], [11, 7], [11, 8], [10, 9], [9, 10],
        [9, 6], [10, 7], [10, 8], [9, 9]
      ];
      const cell = 38; // 16 * 38 = 608px，起始 (1024 - 608)/2 = 208px（四边留白 20.3%）
      const origin = 208;
      const rects = (pts, dx = 0, dy = 0) =>
        pts.map(([x, y]) => `<rect x="${origin + x * cell + dx}" y="${origin + y * cell + dy}" width="${cell}" height="${cell}"/>`).join('');
      let ground = '';
      for (let x = 96; x < 928; x += 64) {
        ground += `<rect x="${x}" y="886" width="32" height="22" fill="#18181B" opacity="0.82"/>`;
      }
      return `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg" shape-rendering="crispEdges">
        <defs>
          <pattern id="dots" width="48" height="48" patternUnits="userSpaceOnUse">
            <rect x="20" y="20" width="8" height="8" fill="#18181B" opacity="0.13"/>
          </pattern>
        </defs>
        <rect width="1024" height="1024" fill="#EDEDE6"/>
        <rect width="1024" height="1024" fill="url(#dots)"/>
        <g fill="#18181B" opacity="0.18">${rects(kPtsClean, 22, 22)}${rects(bPts, 22, 22)}</g>
        <g fill="#18181B">${rects(kPtsClean)}</g>
        <g fill="#29ADFF">${rects(bPts)}</g>
        ${ground}
      </svg>`;
    }
  },
  {
    id: 'seal',
    iconSet: 'AppIconSeal',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="#EFE3C8"/>
            <stop offset="100%" stop-color="#DAC69E"/>
          </linearGradient>
          <radialGradient id="wax" cx="42%" cy="38%" r="60%">
            <stop offset="0%" stop-color="#DC4440"/>
            <stop offset="100%" stop-color="#9E1A22"/>
          </radialGradient>
          <filter id="wsh" x="-20%" y="-20%" width="140%" height="140%">
            <feDropShadow dx="0" dy="16" stdDeviation="18" flood-color="#5A1A12" flood-opacity="0.34"/>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <line x1="0" y1="646" x2="1024" y2="554" stroke="#B59A6B" stroke-width="20"/>
        <path d="${waxBlobPath(512, 512, 336)}" fill="url(#wax)" filter="url(#wsh)"/>
        <circle cx="512" cy="512" r="268" fill="none" stroke="#7A1118" stroke-width="14" opacity="0.72"/>
        <circle cx="512" cy="518" r="268" fill="none" stroke="#F07A72" stroke-width="5" opacity="0.45"/>
        <g transform="translate(0,10)">
          ${knotGroup(0.62, 'fill="#F27A72" opacity="0.52"')}
          ${bracketsGroup(0.62, 'fill="#F27A72" opacity="0.52"')}
        </g>
        ${knotGroup(0.62, 'fill="#7C1219"')}
        ${bracketsGroup(0.62, 'fill="#7C1219"')}
      </svg>`
  },
  {
    id: 'constellation',
    iconSet: 'AppIconConstellation',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <radialGradient id="bg" cx="35%" cy="28%" r="75%">
            <stop offset="0%" stop-color="#1D2D5E"/>
            <stop offset="60%" stop-color="#0E1530"/>
            <stop offset="100%" stop-color="#070A17"/>
          </radialGradient>
          <linearGradient id="st" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#7DD3FC"/>
            <stop offset="50%" stop-color="#C4B5FD"/>
            <stop offset="100%" stop-color="#FDE68A"/>
          </linearGradient>
          <filter id="starGlow" x="-40%" y="-40%" width="180%" height="180%">
            <feGaussianBlur stdDeviation="8" result="b"/>
            <feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <g fill="#FFFFFF" opacity="0.78">
          <circle cx="146" cy="176" r="6"/><circle cx="852" cy="148" r="7.5"/>
          <circle cx="890" cy="804" r="5.5"/><circle cx="174" cy="848" r="7"/>
          <circle cx="520" cy="112" r="5"/><circle cx="910" cy="492" r="4.5"/>
          <circle cx="122" cy="524" r="4.5"/><circle cx="512" cy="912" r="5"/>
        </g>
        ${knotGroup(1.0, 'fill="url(#st)" fill-opacity="0.28" stroke="#E0F2FE" stroke-width="0.72" stroke-dasharray="1.8 1.5"')}
        ${bracketsGroup(1.0, 'fill="#FDE68A"')}
        <g fill="#FFFFFF" filter="url(#starGlow)">
          <circle cx="272" cy="272" r="14"/><circle cx="752" cy="272" r="14"/>
          <circle cx="752" cy="752" r="14"/><circle cx="272" cy="752" r="14"/>
        </g>
      </svg>`
  },
  {
    id: 'sunsetGradient',
    iconSet: 'AppIconSunsetGradient',
    svg: () => `
      <svg viewBox="0 0 1024 1024" width="1024" height="1024" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#FF7A59"/>
            <stop offset="52%" stop-color="#E2508F"/>
            <stop offset="100%" stop-color="#7B5CFF"/>
          </linearGradient>
          <filter id="s" x="-20%" y="-20%" width="140%" height="140%">
            <feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#3A1460" flood-opacity="0.32"/>
          </filter>
        </defs>
        <rect width="1024" height="1024" fill="url(#bg)"/>
        <g filter="url(#s)">
          ${knotGroup(1.0, 'fill="#FFFFFF"')}
          ${bracketsGroup(1.0, 'fill="#FFF2C6"')}
        </g>
      </svg>`
  }
];

function ensureDir(dir) {
  fs.mkdirSync(dir, { recursive: true });
}

function writeJson(filePath, data) {
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2) + '\n', 'utf8');
}

function renderSvgToPng(svgMarkup, outputPng) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'substore-icon-'));
  try {
    const htmlPath = path.join(tmpDir, 'icon.html');
    const rawPng = path.join(tmpDir, 'raw.png');
    const html = `<!DOCTYPE html><html><body style="margin:0;padding:0;width:1024px;height:1024px;overflow:hidden;background:#000;">${svgMarkup}</body></html>`;
    fs.writeFileSync(htmlPath, html, 'utf8');

    execFileSync(CHROME, [
      '--headless=new',
      '--disable-gpu',
      '--hide-scrollbars',
      '--force-device-scale-factor=1',
      '--window-size=1024,1024',
      `--screenshot=${rawPng}`,
      `file://${htmlPath}`
    ], { stdio: 'pipe' });

    // 剥离 alpha 通道，严格输出 1024x1024 不透明 RGB PNG（符合 App Store 规范）
    execFileSync(MAGICK, [
      rawPng,
      '-crop', '1024x1024+0+0',
      '+repage',
      '-alpha', 'off',
      '-colorspace', 'sRGB',
      `PNG24:${outputPng}`
    ], { stdio: 'pipe' });
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

function main() {
  if (!fs.existsSync(CHROME)) {
    throw new Error("未找到 Google Chrome: " + CHROME);
  }
  if (!fs.existsSync(MAGICK)) {
    throw new Error("未找到 ImageMagick: " + MAGICK);
  }

  ensureDir(previewsRoot);
  writeJson(path.join(previewsRoot, "Contents.json"), {
    info: { author: "xcode", version: 1 }
  });

  for (const v of VARIANTS) {
    const masterTmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "substore-mac-icon-"));
    const masterPng = path.join(masterTmpDir, "master-1024.png");
    try {
      renderSvgToPng(v.svg(), masterPng);

      const previewSetDir = path.join(previewsRoot, "icon_preview_" + v.id + ".imageset");
      const previewPng = path.join(previewSetDir, "icon_preview_" + v.id + ".png");
      ensureDir(previewSetDir);

      execFileSync(MAGICK, [
        masterPng,
        "-filter", "Lanczos",
        "-resize", "512x512",
        "-alpha", "off",
        "-strip",
        "PNG24:" + previewPng
      ], { stdio: "pipe" });

      writeJson(path.join(previewSetDir, "Contents.json"), {
        images: [
          {
            filename: "icon_preview_" + v.id + ".png",
            idiom: "universal"
          }
        ],
        info: { author: "xcode", version: 1 },
        properties: {
          "compression-type": "lossy",
          "template-rendering-intent": "original"
        }
      });
    } finally {
      fs.rmSync(masterTmpDir, { recursive: true, force: true });
    }

    console.log("Generated macOS icon_preview_" + v.id + " (512x512)");
  }
}

main();
