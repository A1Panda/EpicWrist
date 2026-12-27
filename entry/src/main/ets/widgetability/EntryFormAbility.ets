// EntryFormAbility.ets —— 桌面服务卡片的提供方（FormExtensionAbility）。
// 职责：
//  - onAddForm：登记卡片实例（ID + 尺寸），先用占位数据立即渲染，再异步推送缓存/联网数据；
//  - onUpdateForm：系统定时刷新（form_config.json 里的 scheduledUpdateTime），按缓存刷新、缓存过期才联网；
//  - onFormEvent：卡片上点“刷新”，强制联网拉最新免费列表并更新卡片；
//  - onRemoveForm：卡片被移除时注销登记。
// 卡面内容与主应用共用 common/WidgetData.ets 的构造逻辑；主应用拉到新数据后也会调用
// updateAllForms 主动推送，桌面卡片与 App 内保持同步。

import { common, Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  GameItem,
  parseFree,
  requestFreeText,
  readLastLists,
  saveLastLists,
  readClaimed,
  readOwned,
  LastLists
} from '../common/EpicFree';
import { currentMobileFree, recordFreeNow } from '../common/FreeHistory';
import {
  WidgetCardData,
  buildWidgetData,
  dimOfFormDimension,
  addWidgetForm,
  removeWidgetForm,
  widgetDimOf,
  updateWidgetForm
} from '../common/WidgetData';

const DOMAIN: number = 0x0000;
const TAG: string = 'EntryFormAbility';
// 缓存视为“新鲜”的窗口：与主应用一致（EPIC 每周四更新，6 小时内不必重新联网）
const FRESH_MS: number = 6 * 3600 * 1000;

export default class EntryFormAbility extends FormExtensionAbility {
  // 卡片被添加到桌面：登记实例并按当前尺寸返回占位的初始内容，真实数据由 syncForm 异步推送
  onAddForm(want: Want): formBindingData.FormBindingData {
    const params = want.parameters;
    let formId: string = '';
    let dim: string = '2*2';
    if (params) {
      const idVal: Object | undefined = params[formInfo.FormParam.IDENTITY_KEY];
      if (idVal !== undefined) {
        formId = String(idVal);
      }
      dim = dimOfFormDimension(params[formInfo.FormParam.DIMENSION_KEY]);
    }
    if (formId.length > 0) {
      addWidgetForm(this.context, formId, dim).catch(() => {
      });
      this.syncForm(formId, dim, false);
    }
    const placeholder: WidgetCardData = buildWidgetData([], [], dim, 0, [], []);
    return formBindingData.createFormBindingData(placeholder);
  }

  // 系统定时刷新（每天 09:30）：默认走本地缓存，缓存过期才联网
  onUpdateForm(formId: string): void {
    this.refreshById(formId, false);
  }

  // 卡片上点“刷新”：强制联网拉最新列表
  onFormEvent(formId: string, message: string): void {
    let refresh: boolean = false;
    try {
      const obj = JSON.parse(message) as Record<string, string>;
      refresh = obj['msg'] === 'refresh';
    } catch (e) {
      refresh = false;
    }
    if (refresh) {
      this.refreshById(formId, true);
    }
  }

  // 卡片被移除：注销登记
  onRemoveForm(formId: string): void {
    removeWidgetForm(this.context, formId).catch(() => {
    });
  }

  private async refreshById(formId: string, forceNet: boolean): Promise<void> {
    const dim: string = await widgetDimOf(this.context, formId);
    await this.syncForm(formId, dim, forceNet);
  }

  // 刷新单个卡片：读“已领取/已拥有” + 列表缓存（过期或强制时联网）→ 构造数据 → updateForm
  private async syncForm(formId: string, dim: string, forceNet: boolean): Promise<void> {
    try {
      const ctx: common.Context = this.context;
      const cached: LastLists | null = await readLastLists(ctx);
      let nowArr: GameItem[] = cached !== null ? cached.nowArr : [];
      let soonArr: GameItem[] = cached !== null ? cached.soonArr : [];
      let at: number = cached !== null ? cached.at : 0;
      const stale: boolean = cached === null || cached.nowArr.length === 0 || Date.now() - cached.at > FRESH_MS;
      if (forceNet || stale) {
        try {
          const text: string = await requestFreeText();
          const lists = parseFree(text);
          if (lists !== null) {
            const mobile: GameItem[] = await currentMobileFree(ctx).catch((): GameItem[] => {
              return [];
            });
            nowArr = lists.nowArr.slice(0);
            for (let i = 0; i < mobile.length; i++) {
              nowArr.push(mobile[i]);
            }
            soonArr = lists.soonArr;
            at = Date.now();
            await saveLastLists(ctx, nowArr, soonArr);
            if (lists.nowArr.length > 0) {
              try {
                await recordFreeNow(ctx, lists.nowArr);
              } catch (e) {
              }
            }
          }
        } catch (e) {
          // 联网失败沿用已有缓存；无缓存则展示空态引导（不抛错）
        }
      }
      const claimed: string[] = await readClaimed(ctx);
      const owned: string[] = await readOwned(ctx);
      const data: WidgetCardData = buildWidgetData(nowArr, soonArr, dim, at, claimed, owned);
      await updateWidgetForm(ctx, formId, data);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'syncForm failed: %{public}s', JSON.stringify(e));
    }
  }
}
