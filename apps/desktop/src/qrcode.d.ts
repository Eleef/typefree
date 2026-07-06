declare module "qrcode" {
  export interface QRCodeToDataURLOptions {
    readonly width?: number;
    readonly margin?: number;
    readonly color?: {
      readonly dark?: string;
      readonly light?: string;
    };
  }

  const QRCode: {
    toDataURL(
      text: string,
      options?: QRCodeToDataURLOptions,
    ): Promise<string>;
  };

  export default QRCode;
}
