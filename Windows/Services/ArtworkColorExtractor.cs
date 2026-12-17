using Lumn.Models;
using SkiaSharp;

namespace Lumn.Services;

public static class ArtworkColorExtractor
{
    private struct Bucket
    {
        public double Weight;
        public double HueSin;
        public double HueCos;
        public double SatSum;
        public double BriSum;
    }

    public static (HsvColor Primary, HsvColor Secondary) Extract(byte[] imageBytes)
    {
        using var decoded = SKBitmap.Decode(imageBytes);
        if (decoded == null)
            return (new HsvColor(0.92, 0.85, 0.96), new HsvColor(0.58, 0.85, 0.96));

        const int size = 48;
        using var resized = decoded.Resize(new SKImageInfo(size, size), SKFilterQuality.Low);
        var bmp = resized ?? decoded;

        const int bucketCount = 36;
        var buckets = new Bucket[bucketCount];

        for (int y = 0; y < bmp.Height; y++)
        {
            for (int x = 0; x < bmp.Width; x++)
            {
                var px = bmp.GetPixel(x, y);
                if (px.Alpha < 128) continue;

                var hsv = HsvColor.FromRgb(px.Red, px.Green, px.Blue);
                if (hsv.Brightness < 0.14 || hsv.Saturation < 0.15) continue;

                double w = Math.Pow(hsv.Saturation, 1.45) * (0.35 + 0.65 * hsv.Brightness);
                int idx = Math.Min(bucketCount - 1, (int)(hsv.Hue * bucketCount));
                double rad = hsv.Hue * 2.0 * Math.PI;
                buckets[idx].Weight += w;
                buckets[idx].HueSin += Math.Sin(rad) * w;
                buckets[idx].HueCos += Math.Cos(rad) * w;
                buckets[idx].SatSum += hsv.Saturation * w;
                buckets[idx].BriSum += hsv.Brightness * w;
            }
        }

        var sorted = Enumerable.Range(0, bucketCount)
            .OrderByDescending(i => buckets[i].Weight)
            .ToArray();

        HsvColor FromBucket(int idx)
        {
            var b = buckets[idx];
            if (b.Weight <= 0) return new HsvColor(0.78, 0.82, 0.95);
            double h = Math.Atan2(b.HueSin, b.HueCos) / (2.0 * Math.PI);
            if (h < 0) h += 1.0;
            double s = Math.Clamp((b.SatSum / b.Weight) * 1.15, 0.55, 1.0);
            double v = Math.Clamp((b.BriSum / b.Weight) * 1.15, 0.75, 1.0);
            return new HsvColor(h, s, v);
        }

        int topIdx = sorted[0];
        if (buckets[topIdx].Weight <= 0.01)
            return (new HsvColor(0.78, 0.82, 0.95), new HsvColor(0.56, 0.85, 0.95));

        var primary = FromBucket(topIdx);
        HsvColor? secondary = null;
        foreach (int idx in sorted.Skip(1))
        {
            if (buckets[idx].Weight < buckets[topIdx].Weight * 0.08) break;
            int dist = Math.Min(Math.Abs(idx - topIdx), bucketCount - Math.Abs(idx - topIdx));
            if (dist >= 4)
            {
                secondary = FromBucket(idx);
                break;
            }
        }

        secondary ??= new HsvColor((primary.Hue + 0.14) % 1.0, Math.Min(1.0, primary.Saturation * 0.95), primary.Brightness);
        return (primary, secondary);
    }
}
