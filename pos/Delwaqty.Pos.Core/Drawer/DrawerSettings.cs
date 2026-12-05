using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Delwaqty.Pos.Core.Drawer
{
    /// <summary>
    /// The cash drawer's settings (856 follow-up: the drawer kick). OFF by default:
    /// a till that starts opening the drawer by itself in a shop that never asked
    /// for it is worse than a till that never opens it.
    ///
    /// The printer name is the Windows print queue the till already prints receipts
    /// to. The drawer hangs off that printer's RJ11 port, so the pulse goes down the
    /// same cable as the paper — no USB path and no second device to install.
    ///
    /// Properties, not fields, on purpose: System.Text.Json does not serialize
    /// fields by default, so a field-based settings file would silently save {}.
    /// </summary>
    public sealed class DrawerSettings
    {
        public const string FileName = "drawer.json";

        public bool Enabled { get; set; }
        public string PrinterName { get; set; }
        public int Pin { get; set; } = DrawerPulse.Pin2;

        /// <summary>True when it is switched on AND has a printer to send the pulse to.</summary>
        [JsonIgnore]
        public bool Ready { get { return Enabled && !string.IsNullOrWhiteSpace(PrinterName); } }

        private static readonly JsonSerializerOptions Options = new JsonSerializerOptions
        {
            PropertyNameCaseInsensitive = true,
        };

        public static DrawerSettings Load(string dataRoot)
        {
            var s = new DrawerSettings();
            try
            {
                var path = Path.Combine(dataRoot ?? "", FileName);
                if (!File.Exists(path)) return s;
                var loaded = JsonSerializer.Deserialize<DrawerSettings>(File.ReadAllText(path), Options);
                if (loaded == null) return s;
                s.Enabled = loaded.Enabled;
                s.PrinterName = loaded.PrinterName;
                s.Pin = DrawerPulse.ValidPin(loaded.Pin) ? loaded.Pin : DrawerPulse.Pin2;
            }
            catch
            {
                // A settings file we cannot read means "off", never a crash at
                // start-up: the drawer is a convenience, not the till.
            }
            return s;
        }

        public void Save(string dataRoot)
        {
            if (!DrawerPulse.ValidPin(Pin)) Pin = DrawerPulse.Pin2;
            File.WriteAllText(Path.Combine(dataRoot, FileName), JsonSerializer.Serialize(this, Options));
        }
    }
}
