#!/usr/bin/env node
/**
 * 服务端补丁：让后台显示完整设备信息和在线状态
 * 用法: node server-patch.js /opt/km-verify/server
 */
const fs = require("fs");
const path = require("path");

const DIR = process.argv[2] || "/opt/km-verify/server";
const F = path.join(DIR, "server.js");
if (!fs.existsSync(F)) { console.error("找不到 " + F); process.exit(1); }

let s = fs.readFileSync(F, "utf8");
const bak = F + ".bak-online";
if (!fs.existsSync(bak)) { fs.writeFileSync(bak, s); console.log("已备份 " + bak); }

let changed = 0;

// ---- 1. 心跳时保存完整设备信息 ----
const oldHb = `      if (body.hostVer) k.hostVer = String(body.hostVer).slice(0, 32);
      if (body.deviceName) k.deviceName = String(body.deviceName).slice(0, 64);`;

const newHb = `      if (body.hostVer) k.hostVer = String(body.hostVer).slice(0, 32);
      if (body.deviceName) k.deviceName = String(body.deviceName).slice(0, 64);
      if (body.deviceModel) k.deviceModel = String(body.deviceModel).slice(0, 32);
      if (body.bundleId) k.bundleId = String(body.bundleId).slice(0, 128);
      if (body.appVer) k.appVer = String(body.appVer).slice(0, 32);
      if (body.appBuild) k.appBuild = String(body.appBuild).slice(0, 32);
      if (body.screen) k.screen = String(body.screen).slice(0, 32);
      if (body.battery !== undefined) k.battery = Number(body.battery);
      if (body.lang) k.lang = String(body.lang).slice(0, 16);
      if (body.region) k.region = String(body.region).slice(0, 8);
      if (body.netType) k.netType = String(body.netType).slice(0, 16);
      // 累计在线时长（秒）
      if (k.lastHeartbeatAt) {
        const gap = (now - new Date(k.lastHeartbeatAt).getTime()) / 1000;
        if (gap > 0 && gap < 60) k.totalOnlineSec = (k.totalOnlineSec || 0) + Math.round(gap);
      }`;

if (s.indexOf(oldHb) >= 0) {
  s = s.replace(oldHb, newHb);
  console.log("✓ 心跳保存完整设备信息");
  changed++;
} else {
  console.log("✗ 未找到心跳保存位置");
}

// ---- 2. 激活时也保存 ----
const oldAct = `      k.deviceName = String(body.deviceName || '').slice(0, 64);`;
if (s.indexOf(oldAct) >= 0 && s.indexOf("k.deviceModel = String(body.deviceModel") < 0) {
  s = s.replace(oldAct, oldAct + `
      if (body.deviceModel) k.deviceModel = String(body.deviceModel).slice(0, 32);
      if (body.bundleId) k.bundleId = String(body.bundleId).slice(0, 128);
      if (body.appVer) k.appVer = String(body.appVer).slice(0, 32);
      if (body.screen) k.screen = String(body.screen).slice(0, 32);
      if (body.battery !== undefined) k.battery = Number(body.battery);
      if (body.netType) k.netType = String(body.netType).slice(0, 16);`);
  console.log("✓ 激活保存设备信息");
  changed++;
}

fs.writeFileSync(F, s);
console.log("\n完成，修改 " + changed + " 处");
