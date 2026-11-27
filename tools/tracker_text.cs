using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class DeedsNavigatorTrackerText
{
    public static Bitmap MakeMask(Bitmap image)
    {
        var bounds = new Rectangle(0, 0, image.Width, image.Height);
        var mask = new Bitmap(image.Width, image.Height, PixelFormat.Format32bppArgb);
        try
        {
            var source = image.LockBits(bounds, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try
            {
                var output = mask.LockBits(bounds, ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                try
                {
                    var row = new byte[image.Width * 4];
                    for (int y = 0; y < image.Height; y++)
                    {
                        Marshal.Copy(IntPtr.Add(source.Scan0, y * source.Stride), row, 0, row.Length);
                        for (int x = 0; x < row.Length; x += 4)
                        {
                            byte ink = IsHudText(row[x + 2], row[x + 1], row[x]) ? (byte)0 : (byte)255;
                            row[x] = row[x + 1] = row[x + 2] = ink;
                            row[x + 3] = 255;
                        }
                        Marshal.Copy(row, 0, IntPtr.Add(output.Scan0, y * output.Stride), row.Length);
                    }
                }
                finally { mask.UnlockBits(output); }
            }
            finally { image.UnlockBits(source); }
            return mask;
        }
        catch
        {
            mask.Dispose();
            throw;
        }
    }

    private static bool IsHudText(int red, int green, int blue)
    {
        // The tracker renders objectives in pale gold and dimmed titles in grey.
        // Preserve their antialiased cores and the saturated colours of active titles.
        bool gold = red >= 145 && Math.Abs(245 * green - 223 * red) <= 2100 &&
                   Math.Abs(245 * blue - 147 * red) <= 2500;
        bool neutral = red >= 76 && Math.Abs(red - green) <= 1 && Math.Abs(green - blue) <= 1;
        bool vivid = (red >= 165 || green >= 165 || blue >= 165) &&
                     (red <= 40 || green <= 40 || blue <= 40);
        return gold || neutral || vivid;
    }
}
