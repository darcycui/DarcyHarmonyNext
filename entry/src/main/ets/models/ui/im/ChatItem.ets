@Observed
export class ChatItem {
  /**
   * 是否为当前登录用户发送的消息
   */
  public isSelf(): boolean {
    return this._self;
  }

  private _id: number;

  public set id(value: number) {
    this._id = value;
  }

  public get id(): number {
    return this._id;
  }

  private _from: string;

  public set from(value: string) {
    this._from = value;
  }

  public get from(): string {
    return this._from;
  }

  private _message: string;

  public set message(value: string) {
    this._message = value;
  }

  public get message(): string {
    return this._message;
  }

  private _time: string;

  public set time(value: string) {
    this._time = value;
  }

  public get time(): string {
    return this._time;
  }

  private _self: boolean;

  constructor(id: number, from: string, message: string, time?: string, self?: boolean) {
    this._id = id;
    this._from = from;
    this._message = message;
    this._time = time !== undefined && time.length > 0 ? time : new Date().toLocaleTimeString();
    this._self = self === true;
  }
}
