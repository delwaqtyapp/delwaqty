using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Auth;
using Delwaqty.Pos.Core.Protection;
using Delwaqty.Pos.Core.Staff;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class StaffTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "staff-" + Guid.NewGuid().ToString("N"));
        public StaffTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private const string Pull =
            "{\"enabled\":true,\"staff\":[" +
            "{\"id\":\"s1\",\"username\":\"amal\",\"full_name\":\"Amal\",\"role\":\"cashier\",\"branch_id\":\"b1\",\"is_active\":true,\"must_change_password\":false,\"permissions\":{},\"flags\":{\"can_sell\":true,\"can_void\":false}}," +
            "{\"id\":\"s2\",\"username\":\"old\",\"full_name\":\"Old\",\"role\":\"cashier\",\"branch_id\":\"b1\",\"is_active\":false,\"must_change_password\":false,\"flags\":{}}," +
            "{\"id\":\"s3\",\"username\":\"new\",\"full_name\":\"New\",\"role\":\"cashier\",\"branch_id\":\"b1\",\"is_active\":true,\"must_change_password\":true,\"flags\":{}}," +
            "{\"username\":\"noid\"}]}";

        private sealed class FakeAuth : IStaffAuth
        {
            public int Calls; public string LastUser;
            public StaffLoginResult Result = new StaffLoginResult { Outcome = StaffLoginOutcome.Ok, Session = new AuthSession { AccessToken = "a", RefreshToken = "r" } };
            public Task<StaffLoginResult> SignInAsync(string merchantId, string username, string password)
            { Calls++; LastUser = username; return Task.FromResult(Result); }
        }

        [Fact]
        public void Parse_Reads_Members_And_Skips_Rows_Without_Id()
        {
            var r = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            Assert.True(r.Enabled);
            Assert.Equal(3, r.Members.Count);
            Assert.True(r.FindById("s1").Can("can_sell"));
            Assert.False(r.FindById("s1").Can("can_void"));
            Assert.False(r.FindById("s1").Can("nope"));
        }

        [Fact]
        public void Active_Staff_Including_First_Password_Are_Offered_Disabled_Are_Not()
        {
            var r = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var c = r.SignInCandidates();
            Assert.Equal(2, c.Count);
            Assert.Equal("amal", c[0].Username);
            Assert.Equal("new", c[1].Username);
        }

        [Fact]
        public void Parse_Returns_Null_On_Garbage_So_The_Last_Roster_Survives()
        {
            Assert.Null(StaffRoster.Parse("not json", DateTimeOffset.UtcNow));
            Assert.Null(StaffRoster.Parse("{}", DateTimeOffset.UtcNow));
            Assert.Null(StaffRoster.Parse("", DateTimeOffset.UtcNow));
        }

        [Fact]
        public void Disabled_Flag_Gives_An_Empty_Roster()
        {
            var r = StaffRoster.Parse("{\"enabled\":false,\"staff\":[]}", DateTimeOffset.UtcNow);
            Assert.False(r.Enabled);
            Assert.Empty(r.Members);
        }

        [Fact]
        public void Cache_Round_Trips_And_Clears()
        {
            var cache = new StaffRosterCache(_dir);
            Assert.Null(cache.Load());
            cache.Save(Pull);
            Assert.Equal(3, cache.Load().Members.Count);
            cache.Save("{\"enabled\":true,\"staff\":[]}");
            Assert.Empty(cache.Load().Members);
            cache.Clear();
            Assert.Null(cache.Load());
        }

        [Fact]
        public async Task StaffPull_Sends_Device_Credentials_To_The_Right_Rpc()
        {
            var stub = new StubHandler().Ok(Pull);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            await client.StaffPull("m-1", "d-1", "sec");
            Assert.Contains("cashier_staff_pull", stub.Requests[0].Url);
            Assert.Contains("\"p_merchant_id\":\"m-1\"", stub.Requests[0].Body);
            Assert.Contains("\"p_device_id\":\"d-1\"", stub.Requests[0].Body);
            Assert.Contains("\"p_device_secret\":\"sec\"", stub.Requests[0].Body);
        }

        [Fact]
        public async Task Login_Client_Maps_Statuses_And_Lowercases_Username()
        {
            var stub = new StubHandler()
                .Ok("{\"access_token\":\"a\",\"refresh_token\":\"r\",\"expires_in\":600,\"staff_id\":\"s1\"}")
                .Respond(HttpStatusCode.Unauthorized, "{\"error\":\"invalid_credentials\"}")
                .Respond((HttpStatusCode)429, "{}")
                .Respond(HttpStatusCode.NotFound, "")
                .Ok("{\"nope\":1}");
            var c = new CashierStaffLoginClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var ok = await c.SignInAsync("m-1", " Amal ", "pw");
            Assert.True(ok.Ok);
            Assert.Equal("s1", ok.StaffId);
            Assert.Contains("cashier-staff-login", stub.Requests[0].Url);
            Assert.Contains("\"username\":\"amal\"", stub.Requests[0].Body);
            Assert.Equal(StaffLoginOutcome.InvalidCredentials, (await c.SignInAsync("m-1", "a", "x")).Outcome);
            Assert.Equal(StaffLoginOutcome.TooManyAttempts, (await c.SignInAsync("m-1", "a", "x")).Outcome);
            Assert.Equal(StaffLoginOutcome.NotDeployed, (await c.SignInAsync("m-1", "a", "x")).Outcome);
            Assert.Equal(StaffLoginOutcome.BadResponse, (await c.SignInAsync("m-1", "a", "x")).Outcome);
        }

        [Fact]
        public async Task Session_Manager_Signs_In_Only_Known_Eligible_Staff()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new FakeAuth();
            var mgr = new StaffSessionManager(auth, () => roster);

            Assert.Null(mgr.ActingStaffId);
            Assert.False((await mgr.SignInAsync("m-1", roster.FindById("s2"), "pw")).Ok);   // disabled
            Assert.False((await mgr.SignInAsync("m-1", new StaffMember { Id = "ghost", Username = "g", IsActive = true }, "pw")).Ok);
            Assert.Equal(0, auth.Calls);

            var res = await mgr.SignInAsync("m-1", roster.FindById("s1"), "pw");
            Assert.True(res.Ok);
            Assert.Equal("amal", auth.LastUser);
            Assert.Equal("s1", mgr.ActingStaffId);
            Assert.True(mgr.IsStaffSignedIn);

            mgr.SignOut();
            Assert.Null(mgr.ActingStaffId);
            Assert.False(mgr.IsStaffSignedIn);
        }

        [Fact]
        public async Task Session_For_A_Different_Staff_Row_Is_Refused()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new FakeAuth();
            auth.Result.StaffId = "someone-else";
            var mgr = new StaffSessionManager(auth, () => roster);
            Assert.False((await mgr.SignInAsync("m-1", roster.FindById("s1"), "pw")).Ok);
            Assert.False(mgr.IsStaffSignedIn);
            auth.Result.StaffId = "S1";   // same row, case differs: accepted
            Assert.True((await mgr.SignInAsync("m-1", roster.FindById("s1"), "pw")).Ok);
        }

        /// <summary>
        /// A person who proved themselves against the sealed verifier with no network is a
        /// real person at the till. What must NOT change is the meaning of IsStaffSignedIn:
        /// it still means "a staff member with a server session", so nothing that reads
        /// Session starts behaving differently.
        /// </summary>
        [Fact]
        public void An_offline_session_names_who_is_at_the_till_without_claiming_a_token()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var mgr = new StaffSessionManager(new FakeAuth(), () => roster);

            mgr.BeginOfflineSession(new OfflineStaffSession { Member = roster.FindById("s1"), SignedInAtUtc = DateTimeOffset.UtcNow });

            Assert.True(mgr.IsOfflineStaffSignedIn);
            Assert.Equal("s1", mgr.ActingStaffId);
            Assert.Equal("s1", mgr.Current.Id);
            Assert.Null(mgr.Session);
            Assert.False(mgr.IsStaffSignedIn);
        }

        [Fact]
        public void Signing_out_clears_the_offline_session_too()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var mgr = new StaffSessionManager(new FakeAuth(), () => roster);
            mgr.BeginOfflineSession(new OfflineStaffSession { Member = roster.FindById("s1"), SignedInAtUtc = DateTimeOffset.UtcNow });

            mgr.SignOut();

            Assert.False(mgr.IsOfflineStaffSignedIn);
            Assert.Null(mgr.Current);
            Assert.Null(mgr.ActingStaffId);
        }

        [Fact]
        public void An_empty_offline_session_is_ignored_rather_than_naming_nobody()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var mgr = new StaffSessionManager(new FakeAuth(), () => roster);

            mgr.BeginOfflineSession(null);
            mgr.BeginOfflineSession(new OfflineStaffSession { Member = null });

            Assert.False(mgr.IsOfflineStaffSignedIn);
            Assert.Null(mgr.ActingStaffId);
        }

        [Fact]
        public async Task Failed_Login_Keeps_The_Previous_State()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new FakeAuth { Result = new StaffLoginResult { Outcome = StaffLoginOutcome.InvalidCredentials } };
            var mgr = new StaffSessionManager(auth, () => roster);
            Assert.False((await mgr.SignInAsync("m-1", roster.FindById("s1"), "bad")).Ok);
            Assert.False(mgr.IsStaffSignedIn);
        }

        [Fact]
        public void Device_Credential_Round_Trips_Sealed()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            DeviceCredentialStore.Save(path, new DeviceCredential { DeviceId = "d-1", Secret = "s3cret" }, p);
            Assert.DoesNotContain("s3cret", File.ReadAllText(path));
            var back = DeviceCredentialStore.Load(path, p, out var unreadable);
            Assert.False(unreadable);
            Assert.Equal("d-1", back.DeviceId);
            Assert.Equal("s3cret", back.Secret);
        }

        /// <summary>
        /// Absent and unreadable are different answers and they call for opposite behaviour:
        /// absent means enrol, unreadable means stop. One null for both is what makes a till
        /// register itself over a credential it simply could not open.
        /// </summary>
        [Fact]
        public void An_absent_credential_is_absent_and_not_unreadable()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            Assert.Null(DeviceCredentialStore.Load(path, p, out var unreadable));
            Assert.False(unreadable);

            DeviceCredentialStore.Save(path, new DeviceCredential { DeviceId = "d-1", Secret = "s3cret" }, p);
            DeviceCredentialStore.Clear(path);
            Assert.Null(DeviceCredentialStore.Load(path, p, out unreadable));
            Assert.False(unreadable);
        }

        [Fact]
        public void A_credential_that_will_not_open_is_unreadable_and_not_absent()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();

            // not the sealed format at all
            File.WriteAllText(path, "garbage");
            Assert.Null(DeviceCredentialStore.Load(path, p, out var unreadable));
            Assert.True(unreadable);

            // sealed, but by another PC's key: the DPAPI blob copied from elsewhere
            DeviceCredentialStore.Save(path, new DeviceCredential { DeviceId = "d-1", Secret = "s3cret" }, TestProtector.New());
            Assert.Null(DeviceCredentialStore.Load(path, p, out unreadable));
            Assert.True(unreadable);

            // an empty file is a file that will not open, not a till that was never registered
            File.WriteAllText(path, "");
            Assert.Null(DeviceCredentialStore.Load(path, p, out unreadable));
            Assert.True(unreadable);
        }

        [Fact]
        public async Task An_unreadable_credential_stops_the_registrar_instead_of_enrolling()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            File.WriteAllText(path, "garbage");
            var stub = new StubHandler();
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));

            Assert.Equal(DeviceRegistrationOutcome.CredentialUnreadable,
                await DeviceRegistrar.EnsureAsync(client, path, p, "m-1", "Till 1", null));

            // the whole point: no registration was attempted, so no second device was created
            Assert.Empty(stub.Requests);
            Assert.Null(client.DeviceId);
            Assert.Contains("لا يمكن قراءتها", DeviceRegistrar.MessageFor(DeviceRegistrationOutcome.CredentialUnreadable));
        }

        [Fact]
        public async Task Registrar_Registers_Once_Seals_The_Secret_And_Reuses_It()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            var stub = new StubHandler().Ok("{\"device_id\":\"d-1\",\"device_secret\":\"s3cret\",\"name\":\"Till 1\"}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            Assert.Equal(DeviceRegistrationOutcome.Ready, await DeviceRegistrar.EnsureAsync(client, path, p, "m-1", "Till 1", null));
            Assert.Contains("cashier_register_device", stub.Requests[0].Url);
            Assert.DoesNotContain("p_branch_id", stub.Requests[0].Body);
            Assert.Equal("d-1", client.DeviceId);
            Assert.DoesNotContain("s3cret", File.ReadAllText(path));

            // second run: no new registration, credential comes from disk
            var stub2 = new StubHandler();
            var client2 = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub2));
            Assert.Equal(DeviceRegistrationOutcome.Ready, await DeviceRegistrar.EnsureAsync(client2, path, p, "m-1", "Till 1", null));
            Assert.Empty(stub2.Requests);
            Assert.Equal("s3cret", client2.DeviceSecret);
        }

        [Fact]
        public async Task Registrar_Maps_Server_Refusals_And_Stores_Nothing()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            var cases = new[]
            {
                (HttpStatusCode.BadRequest, "{\"message\":\"DEVICE_NAME_TAKEN\"}", DeviceRegistrationOutcome.NameTaken),
                (HttpStatusCode.BadRequest, "{\"message\":\"LIMIT_REACHED:devices\"}", DeviceRegistrationOutcome.NoRoom),
                (HttpStatusCode.Forbidden, "{\"message\":\"NOT_ALLOWED\"}", DeviceRegistrationOutcome.NotAllowed),
                (HttpStatusCode.Unauthorized, "{\"message\":\"JWT expired\"}", DeviceRegistrationOutcome.SessionExpired),
            };
            foreach (var c in cases)
            {
                var stub = new StubHandler().Respond(c.Item1, c.Item2);
                var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
                Assert.Equal(c.Item3, await DeviceRegistrar.EnsureAsync(client, path, p, "m-1", "T", null));
                Assert.False(File.Exists(path));
                Assert.Null(client.DeviceId);
            }
            var bad = new StubHandler().Ok("{\"nope\":1}");
            var c2 = new SyncClient("https://x.supabase.co", "anon", new HttpClient(bad));
            Assert.Equal(DeviceRegistrationOutcome.BadResponse, await DeviceRegistrar.EnsureAsync(c2, path, p, "m-1", "T", null));
            Assert.False(File.Exists(path));
        }

        [Fact]
        public async Task Registrar_Never_Throws_When_The_Sealed_Store_Fails()
        {
            var stub = new StubHandler().Ok("{\"device_id\":\"d-1\",\"device_secret\":\"s\"}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            // unwritable path: the directory does not exist
            var bad = Path.Combine(_dir, "missing", "device.cred");
            Assert.Equal(DeviceRegistrationOutcome.StoreFailed,
                await DeviceRegistrar.EnsureAsync(client, bad, TestProtector.New(), "m-1", "T", null));
            Assert.Null(client.DeviceId);
            // the protector factory itself failing
            Assert.Equal(DeviceRegistrationOutcome.StoreFailed,
                await DeviceRegistrar.EnsureAsync(client, Path.Combine(_dir, "d2"),
                    (Func<ILocalProtector>)(() => { throw new InvalidOperationException("locked"); }),
                    "m-1", "T", null));
        }

        [Fact]
        public void NameTaken_Text_Tells_The_Owner_To_Remove_The_Old_Device()
        {
            Assert.Contains("احذف الجهاز القديم", DeviceRegistrar.MessageFor(DeviceRegistrationOutcome.NameTaken));
            Assert.Null(DeviceRegistrar.MessageFor(DeviceRegistrationOutcome.Ready));
            Assert.NotNull(DeviceRegistrar.MessageFor(DeviceRegistrationOutcome.StoreFailed));
        }

        [Fact]
        public async Task Push_And_Close_Carry_The_Device_Only_When_Set()
        {
            var stub = new StubHandler().Ok("[]").Ok("{}").Ok("[]").Ok("{}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            await client.PushOps("m-1", "[]");
            await client.DailyClose("m-1", "sh-1", 5m);
            Assert.DoesNotContain("p_device", stub.Requests[0].Body);
            Assert.DoesNotContain("p_device", stub.Requests[1].Body);
            client.DeviceId = "d-1"; client.DeviceSecret = "sec";
            await client.PushOps("m-1", "[]");
            await client.DailyClose("m-1", "sh-1", 5m);
            foreach (var i in new[] { 2, 3 })
            {
                Assert.Contains("\"p_device_id\":\"d-1\"", stub.Requests[i].Body);
                Assert.Contains("\"p_device_secret\":\"sec\"", stub.Requests[i].Body);
            }
        }
    }
}
