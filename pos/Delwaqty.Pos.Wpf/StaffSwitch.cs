using System;
using System.Threading.Tasks;
using System.Windows;
using Delwaqty.Pos.Core.Staff;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// "Switch staff" for the till: make sure this PC holds its device credential, get the
    /// shop's roster (cached, refreshed when the connection allows), then let the person
    /// pick themselves. The owner session stays the device's base identity; a staff
    /// session only lives until sign-out or restart, so a walked-away till cannot be
    /// resumed by the next person.
    /// </summary>
    public sealed class StaffSwitch
    {
        private readonly StaffSessionManager _manager;
        private readonly StaffRosterCache _cache;
        private readonly Func<Task<StaffRoster>> _refresh;
        private readonly Func<Task<DeviceRegistrationOutcome>> _ensureDevice;
        private readonly string _merchantId;
        private readonly Func<string, string, OfflineSignInResult> _offline;

        public StaffSwitch(StaffSessionManager manager, StaffRosterCache cache,
                           Func<Task<StaffRoster>> refresh,
                           Func<Task<DeviceRegistrationOutcome>> ensureDevice,
                           string merchantId,
                           Func<string, string, OfflineSignInResult> offline = null)
        {
            _offline = offline;
            _manager = manager;
            _cache = cache;
            _refresh = refresh;
            _ensureDevice = ensureDevice;
            _merchantId = merchantId;
        }

        /// <summary>Who to print on the paper: null means the owner session rang the sale.</summary>
        public StaffMember CurrentStaff
        {
            get
            {
                if (_manager == null) return null;
                // Offline is a real person at the till with no token; the paper still needs
                // their name on it.
                return _manager.IsStaffSignedIn || _manager.IsOfflineStaffSignedIn ? _manager.Current : null;
            }
        }

        public StaffSessionManager Manager { get { return _manager; } }

        /// <summary>
        /// Wait for a call with a ceiling: a dead network must not freeze the window. The
        /// caller keeps its cached data and says so; the next attempt tries again.
        /// </summary>
        private static T WaitFor<T>(Task<T> task, int seconds, T fallback)
        {
            try { return task.Wait(TimeSpan.FromSeconds(seconds)) ? task.Result : fallback; }
            catch { return fallback; }
        }

        public void Show(Window owner)
        {
            try
            {
                if (_manager == null) return;

                // The server refuses a staff session that cannot show a device credential,
                // so the device comes first - and a failure is said out loud here, where
                // the cashier asked for the switch, not at startup.
                var outcome = _ensureDevice == null
                    ? DeviceRegistrationOutcome.Ready
                    : WaitFor(_ensureDevice(), 6, DeviceRegistrationOutcome.Network);
                if (outcome != DeviceRegistrationOutcome.Ready)
                {
                    MessageBox.Show(owner, DeviceRegistrar.MessageFor(outcome), "الموظفون",
                        MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }

                var roster = _cache == null ? null : _cache.Load();
                if (roster == null || roster.SignInCandidates().Count == 0)
                    roster = _refresh == null ? roster : WaitFor(_refresh(), 6, null);
                if (roster == null || roster.SignInCandidates().Count == 0)
                {
                    MessageBox.Show(owner,
                        "لا يوجد موظفون متاحون. اتصل بالإنترنت مرة واحدة أو راجع صاحب المحل.",
                        "الموظفون", MessageBoxButton.OK, MessageBoxImage.Information);
                    return;
                }

                var dlg = new StaffSignInDialog(_manager, roster, _merchantId, _offline) { Owner = owner };
                dlg.ShowDialog();
            }
            catch (Exception ex)
            {
                MessageBox.Show(owner, "تعذر فتح شاشة الموظفين: " + ex.Message, "الموظفون",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }
    }
}
