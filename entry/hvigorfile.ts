import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import { HvigorNode, HvigorPlugin } from '@ohos/hvigor';
import * as fs from 'fs';
import * as path from 'path';
import * as crypto from 'crypto';

// ArkTS 卡片页面在打包时必须位于 ets/widgets.abc（及 ets/widget/component_collection.json），
// 否则桌面卡片渲染服务加载失败，卡片整块空白。
// DevEco Studio 的热重载增量构建（HotReloadArkTS）不会产出这两份卡片专用产物，且会清空
// loader_out/default/ets，导致热重载部署的 HAP 丢失卡片内容。这里在打包前做兜底：
//  - 编译输出里有卡片产物：备份下来（同时记录卡片源码指纹）；
//  - 编译输出里没有卡片产物（热重载构建）：用最近一次全量构建的备份补回。
const WIDGET_ARTIFACTS: string[] = ['widgets.abc', 'widget/component_collection.json'];
// 卡片运行时依赖的源码：页面本体 + 共享数据构造逻辑
const WIDGET_SOURCES: string[] = [
  'src/main/ets/widget/pages/WidgetCard.ets',
  'src/main/ets/widget/pages/WidgetCard1x2.ets',
  'src/main/ets/common/WidgetData.ets'
];

function hashWidgetSources(modulePath: string): string {
  const hash = crypto.createHash('sha256');
  for (const rel of WIDGET_SOURCES) {
    const file = path.join(modulePath, rel);
    hash.update(rel);
    if (fs.existsSync(file)) {
      hash.update(fs.readFileSync(file));
    }
  }
  return hash.digest('hex');
}

function ensureDir(dir: string): void {
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
}

function preserveWidgetArtifacts(modulePath: string): void {
  const outEts: string = path.join(modulePath, 'build', 'default', 'intermediates',
    'loader_out', 'default', 'ets');
  const backupRoot: string = path.join(modulePath, 'build', 'widget_artifacts');
  const manifestPath: string = path.join(backupRoot, 'manifest.json');
  const sourceHash: string = hashWidgetSources(modulePath);
  const hasFresh: boolean = fs.existsSync(path.join(outEts, WIDGET_ARTIFACTS[0]));

  if (hasFresh) {
    // 本次构建产出了卡片产物：刷新备份，供后续热重载构建兜底
    for (const rel of WIDGET_ARTIFACTS) {
      const src: string = path.join(outEts, rel);
      if (!fs.existsSync(src)) {
        continue;
      }
      const dst: string = path.join(backupRoot, rel);
      ensureDir(path.dirname(dst));
      fs.copyFileSync(src, dst);
    }
    ensureDir(backupRoot);
    fs.writeFileSync(manifestPath, JSON.stringify({ hash: sourceHash }));
    return;
  }

  if (!fs.existsSync(manifestPath)) {
    console.warn('PreserveWidgetArtifacts: 未找到卡片产物且无可用备份，请执行一次全量构建（Clean Project / Rebuild Project）');
    return;
  }

  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf-8')) as Record<string, string>;
  if (manifest.hash !== sourceHash) {
    console.warn('PreserveWidgetArtifacts: 卡片源码已变化，但本次为热重载增量构建未重新编译卡片，' +
      '已回退为上次全量构建的卡片页面；如需卡片改动生效请执行全量构建');
  }
  for (const rel of WIDGET_ARTIFACTS) {
    const src: string = path.join(backupRoot, rel);
    if (!fs.existsSync(src)) {
      continue;
    }
    const dst: string = path.join(outEts, rel);
    ensureDir(path.dirname(dst));
    fs.copyFileSync(src, dst);
  }
  console.warn('PreserveWidgetArtifacts: 已从备份补回 ets/widgets.abc，热重载部署的 HAP 将包含卡片页面');
}

const widgetArtifactBackupPlugin: HvigorPlugin = {
  pluginId: 'widgetArtifactBackup',
  apply(node: HvigorNode): void {
    // 挂在 PackageHap 的 beforeRun：此时本次编译（全量 CompileArkTS 或热重载 HotReloadArkTS）已完成，
    // 打包尚未开始，补回卡片产物后才能被打进 HAP。
    const packageHap = node.getTaskByName('default@PackageHap');
    if (!packageHap) {
      return;
    }
    packageHap.beforeRun(() => {
      preserveWidgetArtifacts(node.getNodePath());
    });
  }
};

export default {
  system: hapTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: [widgetArtifactBackupPlugin]       /* Custom plugin to extend the functionality of Hvigor. */
}
