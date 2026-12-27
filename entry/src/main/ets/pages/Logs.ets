// Logs.ets —— 运行日志查看页。
// 展示应用持久化日志（最新在上），支持“复制全部”（写系统剪贴板，便于粘贴发给开发者）与“清空”。
// 列表使用 List + LazyForEach：日志最多 500 条，只构建可见区域内的行。

import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { LogEntry, readLogs, clearLogs, formatLog } from '../common/Log';
import { THEME_FOLLOW, AppPal, appPal } from '../common/Theme';

// 外观模式：0=跟随系统 1=固定浅色 2=固定深色；页面取色统一走 pal()（浅/深共用一套键名）

// 日志渲染行：key=稳定键（时间戳+序号），text=格式化后的整行文本
class LogRow {
  key: string = '';
  text: string = '';
}

// LazyForEach 数据源：由日志数组（最新在前）生成行数据
class LogDataSource implements IDataSource {
  private rows: LogRow[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): Object {
    return this.rows[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  // 用正序日志数组重建行数据（展示时倒序：最新在上）
  setData(list: LogEntry[]): void {
    const rows: LogRow[] = [];
    for (let i = list.length - 1; i >= 0; i--) {
      const r: LogRow = new LogRow();
      r.key = list[i].t + '_' + i;
      r.text = formatLog(list[i]);
      rows.push(r);
    }
    this.rows = rows;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }
}

@Entry
@Component
struct Logs {
  @State list: LogEntry[] = [];
  @StorageProp('safeTop') topInset: number = 0;
  @StorageLink('themeMode') themeMode: number = THEME_FOLLOW;
  @StorageProp('sysDark') sysDark: boolean = false;
  private ds: LogDataSource = new LogDataSource();

  // 深浅色当前有效取色板：由外观模式 + 系统真实明暗共同决定
  private pal(): AppPal {
    return appPal(this.themeMode, this.sysDark);
  }

  // 统一轻提示：try/catch 收口（系统接口极端场景会同步抛错）
  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (e) {
    }
  }

  aboutToAppear(): void {
    this.load();
  }

  private load(): void {
    readLogs(this.getUIContext().getHostContext() as common.Context).then((arr: LogEntry[]) => {
      this.list = arr;
      this.ds.setData(arr);
    }).catch(() => {
      this.list = [];
      this.ds.setData([]);
    });
  }

  // 复制全部日志到系统剪贴板（最新在上），供粘贴发给开发者
  private copyAll(): void {
    let text: string = '';
    for (let i = this.list.length - 1; i >= 0; i--) {
      text = text + formatLog(this.list[i]) + '\n';
    }
    if (text.length === 0) {
      this.toast('暂无日志');
      return;
    }
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.toast('已复制 ' + this.list.length + ' 条日志');
    }).catch(() => {
      this.toast('复制失败');
    });
  }

  private clearAll(): void {
    clearLogs(this.getUIContext().getHostContext() as common.Context).then(() => {
      this.list = [];
      this.ds.setData([]);
      this.toast('日志已清空');
    }).catch(() => {
    });
  }

  build() {
    Column() {
      // 顶栏：返回 + 标题 + 复制 + 清空
      Row() {
        Text('‹ 返回')
          .fontSize(16)
          .fontColor(this.pal().COLOR_ACCENT)
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          .accessibilityText('返回')
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })

        Blank()

        Text('运行日志')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal().COLOR_TEXT)

        Blank()

        Text('复制')
          .fontSize(14)
          .fontColor(this.pal().COLOR_ACCENT)
          .padding({ left: 10, right: 10, top: 12, bottom: 12 })
          .accessibilityText('复制全部日志')
          .onClick(() => {
            this.copyAll();
          })

        Text('清空')
          .fontSize(14)
          .fontColor(this.pal().COLOR_WARN)
          .padding({ left: 10, right: 16, top: 12, bottom: 12 })
          .accessibilityText('清空全部日志')
          .onClick(() => {
            this.clearAll();
          })
      }
      .width('100%')
      .padding({ top: this.getUIContext().px2vp(this.topInset) + 4, bottom: 4 })
      .backgroundColor(this.pal().COLOR_BG)
      .border({ width: { bottom: 1 }, color: this.pal().COLOR_LINE })

      if (this.list.length === 0) {
        Column() {
          Text('暂无日志')
            .fontSize(13)
            .fontColor(this.pal().COLOR_SUB)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 4 }) {
          LazyForEach(this.ds, (row: LogRow) => {
            ListItem() {
              Text(row.text)
                .fontSize(11)
                .fontColor(this.pal().COLOR_LOG)
                .width('100%')
            }
          }, (row: LogRow) => row.key)
        }
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, top: 8, bottom: 12 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pal().COLOR_BG)
  }
}
