// Http.ets —— 统一 HTTP GET 文本抓取：连接/读取超时、整体看门狗、非 200 错误归一。
// 原先 EpicFree 与 FreeHistory 各自实现了一套 http.createHttp 请求，行为不一致
// （例如第三方名单没有看门狗，非 200 时 reject 的是 undefined）。统一走这里。

import { BusinessError } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';

// 请求选项：不传时使用默认值（连接 5s / 读取 10s / 看门狗 12s）
export interface HttpGetOptions {
  connectTimeout?: number; // 连接阶段超时
  readTimeout?: number;    // 响应读取超时
  guardMs?: number;        // 整体看门狗（含连接+读取）；<=0 关闭。防止弱网半开连接一直不回调
  header?: Object;         // 自定义请求头
  label?: string;          // 错误信息前缀，便于日志/弹窗定位是哪个请求失败
}

const DEFAULT_CONNECT_MS: number = 5000;
const DEFAULT_READ_MS: number = 10000;
const DEFAULT_GUARD_MS: number = 12000;

// GET 一个文本响应：仅 HTTP 200 时 resolve；超时/网络错误/非 200 一律 reject(BusinessError)
export function httpGetText(url: string, opts?: HttpGetOptions): Promise<string> {
  const label: string = opts !== undefined && opts.label !== undefined ? opts.label : '网络请求';
  const connectTimeout: number = opts !== undefined && opts.connectTimeout !== undefined ?
    opts.connectTimeout : DEFAULT_CONNECT_MS;
  const readTimeout: number = opts !== undefined && opts.readTimeout !== undefined ?
    opts.readTimeout : DEFAULT_READ_MS;
  const guardMs: number = opts !== undefined && opts.guardMs !== undefined ? opts.guardMs : DEFAULT_GUARD_MS;
  const header: Object | undefined = opts !== undefined ? opts.header : undefined;

  return new Promise<string>((resolve, reject) => {
    const req = http.createHttp();
    let done: boolean = false;
    let guard: number = -1;

    const finishErr = (e: BusinessError): void => {
      if (done) {
        return;
      }
      done = true;
      if (guard >= 0) {
        clearTimeout(guard);
      }
      try {
        req.destroy();
      } catch (e2) {
      }
      reject(e);
    };

    if (guardMs > 0) {
      guard = setTimeout(() => {
        const te: BusinessError = {
          code: 10505002,
          name: 'TimeoutError',
          message: label + '超时'
        } as BusinessError;
        finishErr(te);
      }, guardMs);
    }

    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
      expectDataType: http.HttpDataType.STRING
    };
    if (header !== undefined) {
      options.header = header;
    }

    req.request(
      url,
      options,
      (err: BusinessError, data: http.HttpResponse) => {
        if (done) {
          return;
        }
        if (!err && data.responseCode === 200) {
          done = true;
          if (guard >= 0) {
            clearTimeout(guard);
          }
          try {
            req.destroy();
          } catch (e2) {
          }
          resolve(String(data.result));
          return;
        }
        if (err) {
          finishErr(err);
          return;
        }
        // HTTP 层成功但状态码非 200（如 Cloudflare 403）：把状态码放进错误，供上层日志定位
        const be: BusinessError = {
          code: data.responseCode,
          name: 'HttpError',
          message: label + ' HTTP ' + data.responseCode
        } as BusinessError;
        finishErr(be);
      }
    );
  });
}
