// FreeParse.test.ets —— FreeParse（EPIC 免费促销接口纯解析）的本地单元测试。
// 覆盖：正常 BASE_GAME 条目、冬促神秘游戏 offerType=OTHERS、非游戏过滤、折扣非 100% 过滤、
// 领取页 slug 回退链、封面优先级、诊断计数与畸形响应。

import { describe, it, expect } from '@ohos/hypium';
import { parseFree, parseDiagText, FreeLists, GameItem } from '../main/ets/common/FreeParse';

// ---- 与接口返回结构一致的测试夹具类型 ----
interface TDiscount {
  discountPercentage: number;
}

interface TOffer {
  startDate: string;
  endDate: string;
  discountSetting: TDiscount;
}

interface TGroup {
  promotionalOffers: TOffer[];
}

interface TPromos {
  promotionalOffers?: TGroup[];
  upcomingPromotionalOffers?: TGroup[];
}

interface TImage {
  type: string;
  url: string;
}

interface TMapping {
  pageSlug: string;
  pageType: string;
}

interface TCatalogNs {
  mappings: TMapping[];
}

interface TCategory {
  path: string;
}

interface TEl {
  title?: string;
  offerType?: string;
  promotions?: TPromos;
  keyImages?: TImage[];
  catalogNs?: TCatalogNs;
  categories?: TCategory[];
  productSlug?: string | null;
  urlSlug?: string;
}

interface TStore {
  elements: TEl[];
}

interface TCatalog {
  searchStore: TStore;
}

interface TData {
  Catalog: TCatalog;
}

interface TPayload {
  data: TData;
}

const HOUR: number = 3600 * 1000;
const DAY: number = 24 * HOUR;

function offer(startMs: number, endMs: number, pct: number = 0): TOffer {
  return {
    startDate: new Date(startMs).toISOString(),
    endDate: new Date(endMs).toISOString(),
    discountSetting: { discountPercentage: pct }
  };
}

// 正在进行的 100% 免费档
function nowPromo(now: number): TPromos {
  return { promotionalOffers: [{ promotionalOffers: [offer(now - HOUR, now + HOUR)] }] };
}

// 即将开始的 100% 免费档
function soonPromo(now: number, startOffset: number): TPromos {
  return { upcomingPromotionalOffers: [{ promotionalOffers: [offer(now + startOffset, now + startOffset + DAY)] }] };
}

function payload(elements: TEl[]): string {
  const p: TPayload = { data: { Catalog: { searchStore: { elements: elements } } } };
  return JSON.stringify(p);
}

function gameNow(now: number, title: string, type: string = 'BASE_GAME'): TEl {
  return {
    title: title,
    offerType: type,
    promotions: nowPromo(now),
    keyImages: [
      { type: 'OfferImageTall', url: 'https://img/tall.jpg' },
      { type: 'DieselStoreFrontWide', url: 'https://img/wide.jpg' }
    ],
    catalogNs: { mappings: [{ pageSlug: 'slug-' + title, pageType: 'productHome' }] }
  };
}

function has(list: string[], sub: string): boolean {
  for (let i = 0; i < list.length; i++) {
    if (list[i].indexOf(sub) >= 0) {
      return true;
    }
  }
  return false;
}

export default function freeParseTest() {
  describe('FreeParse', () => {
    it('parses_now_and_soon', 0, () => {
      const now: number = Date.now();
      const els: TEl[] = [
        gameNow(now, 'Now Game'),
        {
          title: 'Soon Game',
          offerType: 'EDITION',
          promotions: soonPromo(now, DAY),
          keyImages: [{ type: 'Thumbnail', url: 'https://img/thumb.jpg' }],
          catalogNs: { mappings: [] }
        }
      ];
      const lists: FreeLists | null = parseFree(payload(els));
      expect(lists === null).assertFalse();
      const l: FreeLists = lists as FreeLists;
      expect(l.nowArr.length).assertEqual(1);
      expect(l.nowArr[0].title).assertEqual('Now Game');
      expect(l.nowArr[0].claim).assertEqual('https://store.epicgames.com/p/slug-Now Game');
      expect(l.nowArr[0].img).assertEqual('https://img/wide.jpg');
      expect(l.nowArr[0].sub.indexOf('免费至 ') === 0).assertTrue();
      expect(l.nowArr[0].startMs).assertEqual(Date.parse(offer(now - HOUR, now + HOUR).startDate));
      expect(l.nowArr[0].endMs === undefined).assertFalse();
      expect(l.soonArr.length).assertEqual(1);
      expect(l.soonArr[0].title).assertEqual('Soon Game');
      expect(l.soonArr[0].claim).assertEqual('');
      expect(l.soonArr[0].sub.indexOf(' 起免费') > 0).assertTrue();
      expect(l.total).assertEqual(2);
      expect(l.picked).assertEqual(2);
      expect(l.nonGame).assertEqual(0);
      expect(l.noPromo).assertEqual(0);
      expect(l.noFreeOffer).assertEqual(0);
    });

    it('accepts_others_mystery_game_with_games_category', 0, () => {
      // 回归用例：2026 冬促神秘游戏的 offerType 为 OTHERS，categories 含 games；
      // 旧规则只认 BASE_GAME/EDITION/BUNDLE 会把整批条目过滤掉导致列表为空。
      const now: number = Date.now();
      const el: TEl = {
        title: 'UNBEATABLE',
        offerType: 'OTHERS',
        promotions: nowPromo(now),
        keyImages: [{ type: 'OfferImageTall', url: 'https://img/unbeatable.jpg' }],
        categories: [{ path: 'freegames/vaulted' }, { path: 'freegames' }, { path: 'games' }, { path: 'applications' }],
        catalogNs: { mappings: [] },
        productSlug: 'unbeatable-e0ea49',
        urlSlug: 'holidaysale-mysterygame11-2026'
      };
      const lists: FreeLists | null = parseFree(payload([el]));
      expect(lists === null).assertFalse();
      const l: FreeLists = lists as FreeLists;
      expect(l.nowArr.length).assertEqual(1);
      expect(l.nowArr[0].title).assertEqual('UNBEATABLE');
      // productSlug 优先于 urlSlug
      expect(l.nowArr[0].claim).assertEqual('https://store.epicgames.com/p/unbeatable-e0ea49');
      expect(l.picked).assertEqual(1);
      expect(l.nonGame).assertEqual(0);
    });

    it('filters_others_non_game_and_counts_types', 0, () => {
      const now: number = Date.now();
      const dlc: TEl = {
        title: 'Some Skin Pack',
        offerType: 'OTHERS',
        promotions: nowPromo(now),
        categories: [{ path: 'addons' }]
      };
      const lists: FreeLists | null = parseFree(payload([dlc]));
      const l: FreeLists = lists as FreeLists;
      expect(l.nowArr.length).assertEqual(0);
      expect(l.total).assertEqual(1);
      expect(l.picked).assertEqual(0);
      expect(l.nonGame).assertEqual(1);
      expect(l.skippedTypes).assertEqual('OTHERS×1');
    });

    it('collects_diagnostics_for_mixed_payload', 0, () => {
      const now: number = Date.now();
      const els: TEl[] = [
        gameNow(now, 'OK Game')
      ];
      // 未知 offerType
      const weird: TEl = { title: 'Weird', offerType: 'WEIRD', promotions: nowPromo(now) };
      els.push(weird);
      // 非游戏 OTHERS
      const dlc: TEl = {
        title: 'DLC', offerType: 'OTHERS', promotions: nowPromo(now), categories: [{ path: 'addons' }]
      };
      els.push(dlc);
      // 游戏但无促销信息
      const noPromoEl: TEl = { title: 'No Promo', offerType: 'BASE_GAME' };
      els.push(noPromoEl);
      // 游戏有促销但折扣不是 100%
      const half: TEl = {
        title: 'Half Price',
        offerType: 'BASE_GAME',
        promotions: { promotionalOffers: [{ promotionalOffers: [offer(now - HOUR, now + HOUR, 50)] }] }
      };
      els.push(half);
      // 无标题条目
      const noTitle: TEl = { offerType: 'BASE_GAME', promotions: nowPromo(now) };
      els.push(noTitle);

      const l: FreeLists = parseFree(payload(els)) as FreeLists;
      expect(l.nowArr.length).assertEqual(1);
      expect(l.nowArr[0].title).assertEqual('OK Game');
      expect(l.total).assertEqual(6);
      expect(l.picked).assertEqual(1);
      expect(l.nonGame).assertEqual(3);
      expect(l.noPromo).assertEqual(1);
      expect(l.noFreeOffer).assertEqual(1);
      const types: string[] = l.skippedTypes.split('、');
      expect(has(types, 'WEIRD×1')).assertTrue();
      expect(has(types, 'OTHERS×1')).assertTrue();
      expect(has(types, '(无标题)×1')).assertTrue();
      const diag: string = parseDiagText(l);
      expect(diag.indexOf('接口条目 6 条') === 0).assertTrue();
      expect(diag.indexOf('非游戏/未识别 3 条') > 0).assertTrue();
      expect(diag.indexOf('本期无免费档期 1 条') > 0).assertTrue();
    });

    it('claim_url_fallbacks', 0, () => {
      const now: number = Date.now();
      // productSlug 为占位符 "[]" 时退回 urlSlug
      const placeholder: TEl = {
        title: 'Mystery 12',
        offerType: 'OTHERS',
        promotions: nowPromo(now),
        categories: [{ path: 'games' }],
        catalogNs: { mappings: [] },
        productSlug: '[]',
        urlSlug: 'holidaysale-mysterygame12-2026'
      };
      // 两种 slug 都没有时退回免费专区页
      const bare: TEl = {
        title: 'Bare Game',
        offerType: 'BASE_GAME',
        promotions: nowPromo(now)
      };
      const l: FreeLists = parseFree(payload([placeholder, bare])) as FreeLists;
      const byTitle: Map<string, GameItem> = new Map<string, GameItem>();
      for (const it of l.nowArr) {
        byTitle.set(it.title, it);
      }
      expect((byTitle.get('Mystery 12') as GameItem).claim)
        .assertEqual('https://store.epicgames.com/p/holidaysale-mysterygame12-2026');
      expect((byTitle.get('Bare Game') as GameItem).claim).assertEqual('https://store.epicgames.com/free-games');
    });

    it('picks_image_by_preference_and_fallback', 0, () => {
      const now: number = Date.now();
      // 只有低优先级图时命中 OfferImageTall
      const low: TEl = {
        title: 'Low Prio',
        offerType: 'BASE_GAME',
        promotions: nowPromo(now),
        keyImages: [{ type: 'Thumbnail', url: 'https://img/thumb.jpg' }, { type: 'OfferImageTall', url: 'https://img/tall.jpg' }]
      };
      // 没有命中优先类型时退回第一张有地址的图
      const odd: TEl = {
        title: 'Odd Type',
        offerType: 'BASE_GAME',
        promotions: nowPromo(now),
        keyImages: [{ type: 'SomeNewType', url: 'https://img/new.jpg' }]
      };
      // 无图片
      const noImg: TEl = { title: 'No Img', offerType: 'BASE_GAME', promotions: nowPromo(now) };
      const l: FreeLists = parseFree(payload([low, odd, noImg])) as FreeLists;
      const byTitle: Map<string, GameItem> = new Map<string, GameItem>();
      for (const it of l.nowArr) {
        byTitle.set(it.title, it);
      }
      expect((byTitle.get('Low Prio') as GameItem).img).assertEqual('https://img/tall.jpg');
      expect((byTitle.get('Odd Type') as GameItem).img).assertEqual('https://img/new.jpg');
      expect((byTitle.get('No Img') as GameItem).img).assertEqual('');
    });

    it('sorts_upcoming_by_start_time', 0, () => {
      const now: number = Date.now();
      const later: TEl = { title: 'Later', offerType: 'BASE_GAME', promotions: soonPromo(now, 3 * DAY) };
      const earlier: TEl = { title: 'Earlier', offerType: 'BASE_GAME', promotions: soonPromo(now, DAY) };
      const l: FreeLists = parseFree(payload([later, earlier])) as FreeLists;
      expect(l.soonArr.length).assertEqual(2);
      expect(l.soonArr[0].title).assertEqual('Earlier');
      expect(l.soonArr[1].title).assertEqual('Later');
      expect(l.nowArr.length).assertEqual(0);
    });

    it('caps_now_list_and_ignores_expired', 0, () => {
      const now: number = Date.now();
      const els: TEl[] = [];
      for (let i = 0; i < 4; i++) {
        els.push(gameNow(now, 'G' + i));
      }
      // 已过期的免费档不计入“现在免费”
      const expired: TEl = {
        title: 'Expired',
        offerType: 'BASE_GAME',
        promotions: { promotionalOffers: [{ promotionalOffers: [offer(now - 2 * DAY, now - HOUR)] }] }
      };
      els.push(expired);
      const l: FreeLists = parseFree(payload(els)) as FreeLists;
      expect(l.nowArr.length).assertEqual(3);
      for (const it of l.nowArr) {
        expect(it.title === 'Expired').assertFalse();
      }
      expect(l.noFreeOffer).assertEqual(1);
    });

    it('handles_empty_and_malformed_payloads', 0, () => {
      const empty: FreeLists = parseFree(payload([])) as FreeLists;
      expect(empty.nowArr.length).assertEqual(0);
      expect(empty.soonArr.length).assertEqual(0);
      expect(empty.total).assertEqual(0);
      expect(empty.picked).assertEqual(0);
      expect(parseFree('not json') === null).assertTrue();
      expect(parseFree('{}') === null).assertTrue();
      expect(parseFree('{"data":{}}') === null).assertTrue();
      expect(parseFree('{"data":{"Catalog":{}}}') === null).assertTrue();
      expect(parseFree('{"data":{"Catalog":{"searchStore":{"elements":[]}}}}') === null).assertFalse();
    });
  });
}
