using System;
using System.IO;
using Delwaqty.Pos.Core.Drawer;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The cash drawer: off by default, one ESC/POS pulse down the receipt
    /// printer's cable, and a manual open that always leaves a reason behind.
    /// </summary>
    public class DrawerTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "drawer-" + Guid.NewGuid());
        public DrawerTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        [Fact]
        public void The_Pulse_Is_The_Standard_Esc_Pos_One_On_Either_Connector()
        {
            Assert.Equal(new byte[] { 0x1B, 0x70, 0x00, 0x3C, 0x78 }, DrawerPulse.Build(DrawerPulse.Pin2));
            Assert.Equal(new byte[] { 0x1B, 0x70, 0x01, 0x3C, 0x78 }, DrawerPulse.Build(DrawerPulse.Pin5));
            // An unknown pin falls back to pin 2 rather than sending nonsense.
            Assert.Equal(new byte[] { 0x1B, 0x70, 0x00, 0x3C, 0x78 }, DrawerPulse.Build(9));
        }

        [Fact]
        public void The_Drawer_Never_Opens_Unless_It_Is_On_And_The_Sale_Was_Recorded()
        {
            Assert.False(DrawerPulse.ShouldPulse(false, true));   // off means off
            Assert.False(DrawerPulse.ShouldPulse(true, false));   // no sale, no kick
            Assert.True(DrawerPulse.ShouldPulse(true, true));
            Assert.True(DrawerPulse.ValidPin(2));
            Assert.True(DrawerPulse.ValidPin(5));
            Assert.False(DrawerPulse.ValidPin(3));
            Assert.Equal("بن 5", DrawerPulse.Describe(5));
            Assert.Equal("بن 2", DrawerPulse.Describe(2));
        }

        [Fact]
        public void A_Till_That_Never_Switched_It_On_Starts_With_It_Off()
        {
            var s = DrawerSettings.Load(_dir);           // no file at all
            Assert.False(s.Enabled);
            Assert.False(s.Ready);
            Assert.Equal(DrawerPulse.Pin2, s.Pin);
            Assert.False(new DrawerSettings().Enabled);  // the default object too
        }

        [Fact]
        public void A_Broken_Settings_File_Means_Off_Not_A_Crash_And_Says_So_In_The_Log()
        {
            File.WriteAllText(Path.Combine(_dir, DrawerSettings.FileName), "{ this is not json");
            var s = DrawerSettings.Load(_dir);
            Assert.False(s.Enabled);
            Assert.Equal(DrawerPulse.Pin2, s.Pin);
            // A shop that swears it switched the drawer on gets an answer.
            var log = File.ReadAllText(Path.Combine(_dir, DrawerLog.FileName));
            Assert.Contains("settings", log);
            Assert.Contains("unreadable", log);
        }

        [Fact]
        public void Settings_Roundtrip_And_A_Bad_Pin_Falls_Back_To_Pin_2()
        {
            new DrawerSettings { Enabled = true, PrinterName = "EPSON TM-T20III", Pin = DrawerPulse.Pin5 }.Save(_dir);
            var back = DrawerSettings.Load(_dir);
            Assert.True(back.Enabled);
            Assert.True(back.Ready);
            Assert.Equal("EPSON TM-T20III", back.PrinterName);
            Assert.Equal(DrawerPulse.Pin5, back.Pin);

            File.WriteAllText(Path.Combine(_dir, DrawerSettings.FileName),
                "{\"Enabled\":true,\"PrinterName\":\"X\",\"Pin\":7}");
            Assert.Equal(DrawerPulse.Pin2, DrawerSettings.Load(_dir).Pin);
        }

        [Fact]
        public void Enabled_Without_A_Printer_Is_Not_Ready()
        {
            var s = new DrawerSettings { Enabled = true, PrinterName = "   " };
            Assert.False(s.Ready);
        }

        [Fact]
        public void A_Manual_Open_Leaves_Its_Reason_In_The_Log()
        {
            DrawerLog.Append(_dir, new DateTimeOffset(2026, 12, 5, 21, 30, 0, TimeSpan.FromHours(2)),
                "no_sale", "تسليم فكة", null);
            DrawerLog.Append(_dir, new DateTimeOffset(2026, 12, 5, 21, 31, 0, TimeSpan.FromHours(2)),
                "sale", null, "OpenPrinter 1801");
            var text = File.ReadAllText(Path.Combine(_dir, DrawerLog.FileName));
            Assert.Contains("no_sale", text);
            Assert.Contains("تسليم فكة", text);
            Assert.Contains("ok", text);
            Assert.Contains("sale", text);
            Assert.Contains("OpenPrinter 1801", text);
            Assert.Contains("fail", text);
            // A log that cannot be written must never throw into a sale.
            DrawerLog.Append(null, DateTimeOffset.UtcNow, "sale", null, null);
            DrawerLog.Append(_dir, DateTimeOffset.UtcNow, "no_sale", "سبب", null);
        }
    }
}
