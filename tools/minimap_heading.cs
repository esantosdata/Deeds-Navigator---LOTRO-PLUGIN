using System;
using System.Collections.Generic;
using System.Drawing;

// Reads the visible player glyph inside the ordinary north-up compass.
public static class DeedsNavigatorMinimapHeading
{
    private const double FullTurn = 2 * Math.PI;
    private const int RimSamples = 20;

    private struct Ray
    {
        public double X, Y, Radius;

        public Ray(double x, double y)
        {
            X = x;
            Y = y;
            Radius = Math.Sqrt(x * x + y * y);
        }
    }

    public static double? Read(Bitmap screenshot, double coordinateX, double coordinateY)
    {
        int left = Math.Max(0, (int)Math.Floor(coordinateX - 34));
        int right = Math.Min(screenshot.Width - 1, (int)Math.Ceiling(coordinateX + 34));
        int top = Math.Max(0, (int)Math.Floor(coordinateY - 235));
        int bottom = Math.Min(screenshot.Height - 1, (int)Math.Floor(coordinateY - 60));
        if (left > right || top > bottom)
            return null;

        var centers = new bool[right - left + 1, bottom - top + 1];
        for (int y = top; y <= bottom; y++)
            for (int x = left; x <= right; x++)
                centers[x - left, y - top] = IsCream(screenshot.GetPixel(x, y));

        double? result = null;
        var bestCenter = PointF.Empty;
        double bestScore = 0;
        int bestRim = 0;
        bool ambiguous = false;
        for (int y = top; y <= bottom; y++)
        {
            for (int x = left; x <= right; x++)
            {
                if (!centers[x - left, y - top])
                    continue;

                // The bright center can have a dark pixel splitting it in two.
                int count = 0, xs = 0, ys = 0;
                for (int cy = Math.Max(top, y - 2); cy <= Math.Min(bottom, y + 2); cy++)
                    for (int cx = Math.Max(left, x - 2); cx <= Math.Min(right, x + 2); cx++)
                        if (centers[cx - left, cy - top])
                        {
                            centers[cx - left, cy - top] = false;
                            count++;
                            xs += cx;
                            ys += cy;
                        }

                if (count > 16)
                    continue;
                var center = new PointF((float)xs / count, (float)ys / count);
                double distanceToText = coordinateY - center.Y;
                double scale = Math.Max(0.65, Math.Min(1.6, distanceToText / 140));
                double concentration;
                double? angle = ReadNeedle(screenshot, center, scale, out concentration);
                if (!angle.HasValue)
                    continue;

                int rim = MeasureRim(screenshot, center, distanceToText);
                if (rim < 10)
                    continue;
                double score = rim * 100 + concentration * 25 - Math.Abs(center.X - coordinateX);
                bool apart = result.HasValue && Math.Abs(bestCenter.X - center.X) + Math.Abs(bestCenter.Y - center.Y) > 8 * scale;
                if (score > bestScore)
                {
                    ambiguous = apart && rim - bestRim <= 1;
                    bestScore = score;
                    bestRim = rim;
                    bestCenter = center;
                    result = angle;
                }
                else if (apart && bestRim - rim <= 1)
                {
                    ambiguous = true;
                }
            }
        }
        return ambiguous ? null : result;
    }

    private static double? ReadNeedle(Bitmap screenshot, PointF center, double scale, out double concentration)
    {
        concentration = 0;
        double radius = 15 * scale;
        var red = new List<Ray>();
        int sectors = 0, inner = 0;
        for (int y = Math.Max(0, (int)Math.Floor(center.Y - radius));
             y <= Math.Min(screenshot.Height - 1, (int)Math.Ceiling(center.Y + radius)); y++)
        {
            for (int x = Math.Max(0, (int)Math.Floor(center.X - radius));
                 x <= Math.Min(screenshot.Width - 1, (int)Math.Ceiling(center.X + radius)); x++)
            {
                var ray = new Ray(x - center.X, y - center.Y);
                if (ray.Radius > radius || !IsRed(screenshot.GetPixel(x, y)))
                    continue;

                red.Add(ray);
                if (ray.Radius <= 7.1 * scale)
                {
                    int sector = (int)Math.Floor((Math.Atan2(ray.Y, ray.X) + Math.PI) * 12 / FullTurn) % 12;
                    sectors |= 1 << sector;
                    inner++;
                }
            }
        }

        double areaScale = scale * scale;
        if (red.Count < Math.Round(32 * areaScale) || red.Count > Math.Round(180 * areaScale)
            || inner < Math.Round(16 * areaScale) || CountSectors(sectors) < 7)
            return null;

        red.Sort((a, b) => b.Radius.CompareTo(a.Radius));
        int samples = Math.Min(red.Count, Math.Max(4, (int)Math.Round(6 * scale)));
        double dx = 0, dy = 0, lengths = 0;
        for (int index = 0; index < samples; index++)
        {
            dx += red[index].X;
            dy += red[index].Y;
            lengths += red[index].Radius;
        }
        concentration = Math.Sqrt(dx * dx + dy * dy) / lengths;
        if (concentration < 0.68)
            return null;
        return (Math.Atan2(dx, -dy) * 180 / Math.PI + 360) % 360;
    }

    private static int CountSectors(int mask)
    {
        int count = 0;
        while (mask != 0)
        {
            mask &= mask - 1;
            count++;
        }
        return count;
    }

    private static int MeasureRim(Bitmap screenshot, PointF center, double distanceToText)
    {
        int first = Math.Max(42, (int)Math.Floor(distanceToText * .60));
        int last = Math.Min(165, (int)Math.Ceiling(distanceToText * .84));
        int best = 0;
        for (int radius = first; radius <= last; radius += 2)
        {
            int hits = 0;
            for (int point = 0; point < RimSamples; point++)
            {
                double angle = point * FullTurn / RimSamples;
                for (int pad = -3; pad <= 3; pad += 3)
                {
                    int x = (int)Math.Round(center.X + (radius + pad) * Math.Cos(angle));
                    int y = (int)Math.Round(center.Y + (radius + pad) * Math.Sin(angle));
                    if (x < 0 || y < 0 || x >= screenshot.Width || y >= screenshot.Height)
                        continue;
                    if (IsGold(screenshot.GetPixel(x, y)))
                    {
                        hits++;
                        break;
                    }
                }
            }
            best = Math.Max(best, hits);
        }
        return best;
    }

    private static bool IsCream(Color color)
    {
        return color.R >= 208 && color.G >= 185 && color.B >= 150 && color.R - color.B <= 75 &&
            Math.Abs(color.G - color.B) <= 68;
    }

    private static bool IsRed(Color color)
    {
        return color.R >= 124 && color.R - color.G >= 46 && color.R - color.B >= 29 &&
            color.G < color.R * .69 && color.B < color.R * .82;
    }

    private static bool IsGold(Color color)
    {
        return color.R >= 150 && color.G >= 101 && color.G - color.B >= 45 &&
            color.R - color.G >= 8 && color.B <= 142;
    }
}

