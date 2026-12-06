#!/usr/bin/env node
/**
 * Drive Play バージョン自動更新スクリプト
 *
 *   npm run version:bump   … パッチを +0.0.1 し、以下 3 か所を同期
 *                             - package.json の version
 *                             - Config/Version.xcconfig の MARKETING_VERSION / CURRENT_PROJECT_VERSION
 *                             - Drive Play.xcodeproj のターゲット設定 MARKETING_VERSION / CURRENT_PROJECT_VERSION
 *                               （project.xcproj 形式・従来の project.pbxproj 形式の両対応）
 *   npm run version:check  … 整合性のみ確認（変更しない）
 *
 * ルール（GEMINI.md）:
 *   - 初期値 1.0.0、GitHub プッシュ前（コミット前）に必ず実行
 *   - 不一致時は自動修正せずエラー終了（原因をユーザーへ報告すること）
 *   - 日時表示は Asia/Tokyo
 */
'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const PACKAGE_JSON = path.join(ROOT, 'package.json');
const VERSION_XCCONFIG = path.join(ROOT, 'Config', 'Version.xcconfig');
const XCODEPROJ_DIR = path.join(ROOT, 'Drive Play.xcodeproj');

const SEMVER = /^(\d+)\.(\d+)\.(\d+)$/;

// xcconfig:  MARKETING_VERSION = 1.0.0
const XC_MARKETING_RE = /^(\s*MARKETING_VERSION\s*=\s*)(\S+)(\s*)$/gm;
const XC_BUILD_RE = /^(\s*CURRENT_PROJECT_VERSION\s*=\s*)(\S+)(\s*)$/gm;

// project.xcproj（JSON 形式）:  "MARKETING_VERSION": "1.0.0",
const JSON_MARKETING_RE = /("MARKETING_VERSION"\s*:\s*")([^"]*)(")/g;
const JSON_BUILD_RE = /("CURRENT_PROJECT_VERSION"\s*:\s*")([^"]*)(")/g;

// project.pbxproj（従来形式）:  MARKETING_VERSION = 1.0.0;
const PBX_MARKETING_RE = /(\bMARKETING_VERSION\s*=\s*"?)([^";\s]+)("?\s*;)/g;
const PBX_BUILD_RE = /(\bCURRENT_PROJECT_VERSION\s*=\s*"?)([^";\s]+)("?\s*;)/g;

function jstNow() {
  return new Intl.DateTimeFormat('ja-JP', {
    timeZone: 'Asia/Tokyo',
    year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit',
    hour12: false,
  }).format(new Date()) + ' JST';
}

function fail(message) {
  console.error(`[version] エラー: ${message}`);
  process.exit(1);
}

function sleep(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

// 同期フォルダ等によるロック（EBUSY / EPERM 等）に備えて数回リトライする
function withRetry(label, fn) {
  const retryable = new Set(['EBUSY', 'EPERM', 'EACCES', 'EAGAIN']);
  for (let attempt = 1; ; attempt++) {
    try {
      return fn();
    } catch (err) {
      if (!retryable.has(err.code) || attempt >= 5) {
        fail(`${label} に失敗しました (${err.code || err.message})。`);
      }
      console.warn(`[version] ${label} がロックされています (${err.code})。再試行 ${attempt}/5 ...`);
      sleep(500 * attempt);
    }
  }
}

function readText(file) {
  if (!fs.existsSync(file)) fail(`ファイルが見つかりません: ${path.relative(ROOT, file)}`);
  const text = withRetry(`読み込み(${path.basename(file)})`, () => fs.readFileSync(file, 'utf8'));
  // Windows のエディタ/PowerShell が付与する UTF-8 BOM を除去（書き戻し時は BOM なし）
  return text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
}

function writeText(file, text) {
  withRetry(`書き込み(${path.basename(file)})`, () => fs.writeFileSync(file, text, 'utf8'));
}

/** 正規表現の全マッチ値を取得 */
function allValues(text, re) {
  re.lastIndex = 0;
  return Array.from(text.matchAll(re), (m) => m[2]);
}

/** 全マッチが同一値であることを確認して返す */
function uniqueValue(label, values) {
  if (values.length === 0) fail(`${label} が見つかりません`);
  const set = new Set(values);
  if (set.size !== 1) fail(`${label} に複数の異なる値があります: ${[...set].join(', ')}`);
  return values[0];
}

/** Xcode プロジェクトファイルを特定（project.xcproj 優先、無ければ project.pbxproj） */
function locateXcodeProject() {
  const candidates = [
    { file: path.join(XCODEPROJ_DIR, 'project.xcproj'), marketing: JSON_MARKETING_RE, build: JSON_BUILD_RE },
    { file: path.join(XCODEPROJ_DIR, 'project.pbxproj'), marketing: PBX_MARKETING_RE, build: PBX_BUILD_RE },
  ];
  const found = candidates.find((c) => fs.existsSync(c.file));
  if (!found) fail(`Xcode プロジェクトファイルが見つかりません: ${path.relative(ROOT, XCODEPROJ_DIR)}/project.(xcproj|pbxproj)`);
  return found;
}

function parseBuildNumber(label, raw) {
  const n = Number.parseInt(raw, 10);
  if (!Number.isInteger(n) || n < 1 || String(n) !== raw) fail(`${label} が正の整数ではありません: "${raw}"`);
  return n;
}

function main() {
  const checkOnly = process.argv.includes('--check');

  // package.json
  const pkgText = readText(PACKAGE_JSON);
  let pkg;
  try {
    pkg = JSON.parse(pkgText);
  } catch (e) {
    fail(`package.json の JSON 解析に失敗しました: ${e.message}`);
  }
  const pkgVersion = String(pkg.version || '');
  const pkgMatch = SEMVER.exec(pkgVersion);
  if (!pkgMatch) fail(`package.json の version が X.Y.Z 形式ではありません: "${pkgVersion}"`);

  // Version.xcconfig
  const xcText = readText(VERSION_XCCONFIG);
  const xcVersion = uniqueValue('Version.xcconfig の MARKETING_VERSION', allValues(xcText, XC_MARKETING_RE));
  const xcBuild = parseBuildNumber('Version.xcconfig の CURRENT_PROJECT_VERSION',
    uniqueValue('Version.xcconfig の CURRENT_PROJECT_VERSION', allValues(xcText, XC_BUILD_RE)));

  // Xcode プロジェクト
  const proj = locateXcodeProject();
  const projName = path.relative(ROOT, proj.file);
  const projText = readText(proj.file);
  const projVersion = uniqueValue(`${projName} の MARKETING_VERSION`, allValues(projText, proj.marketing));
  const projBuild = parseBuildNumber(`${projName} の CURRENT_PROJECT_VERSION`,
    uniqueValue(`${projName} の CURRENT_PROJECT_VERSION`, allValues(projText, proj.build)));

  if (pkgVersion !== xcVersion || pkgVersion !== projVersion) {
    fail(`バージョン不一致: package.json=${pkgVersion} / Version.xcconfig=${xcVersion} / ${projName}=${projVersion}。自動修正は行いません。原因を確認してください。`);
  }
  if (xcBuild !== projBuild) {
    fail(`ビルド番号不一致: Version.xcconfig=${xcBuild} / ${projName}=${projBuild}。自動修正は行いません。原因を確認してください。`);
  }

  if (checkOnly) {
    console.log(`[version] OK: ${pkgVersion} (build ${xcBuild}) — ${jstNow()}`);
    return;
  }

  const [, major, minor, patch] = pkgMatch;
  const nextVersion = `${major}.${minor}.${Number(patch) + 1}`;
  const nextBuild = xcBuild + 1;

  pkg.version = nextVersion;
  const newPkgText = JSON.stringify(pkg, null, 2) + '\n';
  const newXcText = xcText
    .replace(XC_MARKETING_RE, `$1${nextVersion}$3`)
    .replace(XC_BUILD_RE, `$1${nextBuild}$3`);
  const newProjText = projText
    .replace(proj.marketing, `$1${nextVersion}$3`)
    .replace(proj.build, `$1${nextBuild}$3`);

  writeText(PACKAGE_JSON, newPkgText);
  writeText(VERSION_XCCONFIG, newXcText);
  writeText(proj.file, newProjText);

  // 書き込み結果の検証（成功したフリをしない）
  const vPkg = JSON.parse(readText(PACKAGE_JSON)).version;
  const vXc = allValues(readText(VERSION_XCCONFIG), XC_MARKETING_RE);
  const vProjText = readText(proj.file);
  const vProj = allValues(vProjText, proj.marketing);
  const vProjBuild = allValues(vProjText, proj.build);
  const ok = vPkg === nextVersion
    && vXc.length > 0 && vXc.every((v) => v === nextVersion)
    && vProj.length > 0 && vProj.every((v) => v === nextVersion)
    && vProjBuild.length > 0 && vProjBuild.every((v) => v === String(nextBuild));
  if (!ok) {
    fail(`書き込み後の検証に失敗しました（package.json=${vPkg}, xcconfig=${vXc.join(',')}, project=${vProj.join(',')}）。手動で状態を確認してください。`);
  }

  console.log(`[version] ${pkgVersion} → ${nextVersion} (build ${xcBuild} → ${nextBuild}) — ${jstNow()}`);
  console.log(`[version] 更新: package.json, Config/Version.xcconfig, ${projName}`);
}

main();
