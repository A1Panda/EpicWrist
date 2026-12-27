// WidgetCard1x2.ets —— 1*2 横条卡片的 ArkUI 页面。
// 与 2*2 / 2*4 / 4*4 卡片共用同一份绑定数据（WidgetData.ets 构造），只是版式改为单行横排：
// 左侧两行文字（主标题 + 首款游戏与截止时间），右侧“刷新”入口；点其余区域打开应用。

// 卡片事件参数（显式声明类型，避免 ArkTS 未类型化对象字面量；
// 多个卡片页同属一个编译单元，顶层命名需避开 WidgetCard.ets 中的同名声明）
interface StripEventParams {
  msg?: string;
  from?: string;
}

interface StripAction {
  action: string;
  abilityName?: string;
  params?: StripEventParams;
}

// 卡片页需要显式提供 LocalStorage：系统会把 formBindingData 注入其中，页面通过 @LocalStorageProp 接收
let stripStorage = new LocalStorage();

@Entry(stripStorage)
@Component
struct WidgetCard1x2 {
  @LocalStorageProp('headline') headline: string = '正在获取本周免费…';
  @LocalStorageProp('t1') t1: string = '';
  @LocalStorageProp('m1') m1: string = '';
  @LocalStorageProp('updated') updated: string = '';
  @LocalStorageProp('empty') empty: string = '1';

  // 刷新按钮：只通知卡片提供方拉新数据，不打开应用
  private tapRefresh(): void {
    const params: StripEventParams = { msg: 'refresh' };
    const action: StripAction = { action: 'message', params: params };
    postCardAction(this, action);
  }

  // 点卡片其余区域：打开应用主页
  private tapOpen(): void {
    const params: StripEventParams = { from: 'widget' };
    const action: StripAction = { action: 'router', abilityName: 'EntryAbility', params: params };
    postCardAction(this, action);
  }

  // 第二行：无数据显示引导；有数据时拼“首款游戏 · 状态/截止时间”，无首款则退回更新时间
  private detailLine(): string {
    if (this.empty === '1') {
      return '点开应用查看本周免费游戏';
    }
    if (this.t1.length === 0) {
      return this.updated;
    }
    return this.m1.length > 0 ? this.t1 + ' · ' + this.m1 : this.t1;
  }

  build() {
    Row() {
      Column({ space: 4 }) {
        Text(this.headline)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.detailLine())
          .fontSize(11)
          .fontColor(this.empty === '1' ? '#9AA8BD' : '#8DB4FF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)

      Text('刷新')
        .fontSize(11)
        .fontColor('#8DB4FF')
        .padding({ left: 10, right: 2, top: 4, bottom: 4 })
        .onClick(() => {
          this.tapRefresh();
        })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 10, top: 8, bottom: 8 })
    .backgroundColor('#0F1622')
    .borderRadius(16)
    .onClick(() => {
      this.tapOpen();
    })
  }
}
