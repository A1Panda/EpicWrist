// WidgetCard.ets —— 桌面服务卡片的 ArkUI 页面。
// 卡片数据由 EntryFormAbility / 主应用通过 formBindingData 注入到 LocalStorage，
// 这里用 @LocalStorageProp 接收；小卡（2*2）展示本期概况 + 首款游戏，大/高卡（2*4、4*4）最多列 3 款。
// 交互：点“刷新”发 message 事件让卡片提供方联网刷新；点卡片其余区域发 router 事件打开应用。

// 卡片事件参数（显式声明类型，避免 ArkTS 未类型化对象字面量）
interface CardEventParams {
  msg?: string;
  from?: string;
}

interface CardAction {
  action: string;
  abilityName?: string;
  params?: CardEventParams;
}

// 卡片页需要显式提供 LocalStorage：系统会把 formBindingData 注入其中，页面通过 @LocalStorageProp 接收
let storage = new LocalStorage();

@Entry(storage)
@Component
struct WidgetCard {
  @LocalStorageProp('dim') dim: string = 'small';
  @LocalStorageProp('headline') headline: string = '正在获取本周免费…';
  @LocalStorageProp('t1') t1: string = '';
  @LocalStorageProp('m1') m1: string = '';
  @LocalStorageProp('t2') t2: string = '';
  @LocalStorageProp('m2') m2: string = '';
  @LocalStorageProp('t3') t3: string = '';
  @LocalStorageProp('m3') m3: string = '';
  @LocalStorageProp('sub') sub: string = '';
  @LocalStorageProp('updated') updated: string = '';
  @LocalStorageProp('empty') empty: string = '1';

  // 刷新按钮：只通知卡片提供方拉新数据，不打开应用
  private tapRefresh(): void {
    const params: CardEventParams = { msg: 'refresh' };
    const action: CardAction = { action: 'message', params: params };
    postCardAction(this, action);
  }

  // 点卡片空白/内容区：打开应用主页
  private tapOpen(): void {
    const params: CardEventParams = { from: 'widget' };
    const action: CardAction = { action: 'router', abilityName: 'EntryAbility', params: params };
    postCardAction(this, action);
  }

  build() {
    Column() {
      // 卡片头部：应用名 + 刷新入口
      Row() {
        Text('EPIC 喜加一')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#8DB4FF')
        Blank()
        Text('刷新')
          .fontSize(11)
          .fontColor('#8DB4FF')
          .padding({ left: 8, right: 2, top: 2, bottom: 2 })
          .onClick(() => {
            this.tapRefresh();
          })
      }
      .width('100%')

      if (this.dim === 'small') {
        // 小卡（2*2）：主标题 + 首款游戏
        Column({ space: 4 }) {
          Text(this.headline)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.empty === '1') {
            Text('点开应用查看本周免费游戏')
              .fontSize(11)
              .fontColor('#9AA8BD')
              .maxLines(2)
              .width('100%')
          } else {
            Text(this.t1)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#E8EEF8')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.m1)
              .fontSize(11)
              .fontColor('#8DB4FF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Start)
      } else {
        // 大/高卡（2*4、4*4）：最多列 3 款免费游戏
        Column({ space: 8 }) {
          Text(this.headline)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.empty === '1') {
            Text('点右上角刷新，或打开应用查看本周免费游戏')
              .fontSize(12)
              .fontColor('#9AA8BD')
              .maxLines(2)
              .width('100%')
          } else {
            if (this.t1.length > 0) {
              Column({ space: 2 }) {
                Text(this.t1)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E8EEF8')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.m1)
                  .fontSize(11)
                  .fontColor('#8DB4FF')
                  .maxLines(1)
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            if (this.t2.length > 0) {
              Column({ space: 2 }) {
                Text(this.t2)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E8EEF8')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.m2)
                  .fontSize(11)
                  .fontColor('#8DB4FF')
                  .maxLines(1)
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            if (this.t3.length > 0) {
              Column({ space: 2 }) {
                Text(this.t3)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E8EEF8')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.m3)
                  .fontSize(11)
                  .fontColor('#8DB4FF')
                  .maxLines(1)
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            if (this.sub.length > 0) {
              Text(this.sub)
                .fontSize(11)
                .fontColor('#9AA8BD')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)
        .alignItems(HorizontalAlign.Start)
      }

      // 底部更新时间（小字）
      Text(this.updated)
        .fontSize(9)
        .fontColor('#66758C')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 8 })
    .backgroundColor('#0F1622')
    .borderRadius(16)
    .onClick(() => {
      this.tapOpen();
    })
  }
}
