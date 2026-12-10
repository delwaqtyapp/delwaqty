using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>Scripted HTTP responses for client tests, capturing requests.</summary>
    internal sealed class StubHandler : HttpMessageHandler
    {
        public readonly List<(HttpMethod Method, string Url, string Body)> Requests =
            new List<(HttpMethod, string, string)>();

        /// <summary>The Authorization header each request carried, when it carried one.</summary>
        public readonly List<string> Authorizations = new List<string>();
        private readonly Queue<(HttpStatusCode Code, string Body)> _responses =
            new Queue<(HttpStatusCode, string)>();
        private readonly Queue<Exception> _throws = new Queue<Exception>();

        public StubHandler Respond(HttpStatusCode code, string body)
        {
            _responses.Enqueue((code, body));
            return this;
        }

        /// <summary>Runs inside the next sends, after the request is captured and before the answer.</summary>
        public Action OnSend;

        public StubHandler Ok(string body) { return Respond(HttpStatusCode.OK, body); }

        /// <summary>
        /// Answers any request whose URL contains <paramref name="urlPart"/>, before the scripted
        /// queue is touched. A call that is not part of the thing under test (a state read that
        /// guards a push, say) belongs here: otherwise it eats the scripted answer meant for the
        /// push, and the test would be measuring the wrong request.
        /// </summary>
        /// <summary>The requests that pushed operations, without the state reads that guard them.</summary>
        public List<(HttpMethod Method, string Url, string Body)> Pushes
        {
            get
            {
                var pushes = new List<(HttpMethod, string, string)>();
                foreach (var r in Requests)
                    if (r.Url.Contains("cashier_sync_push")) pushes.Add(r);
                return pushes;
            }
        }

        public readonly Dictionary<string, string> Routes = new Dictionary<string, string>();

        public StubHandler Route(string urlPart, string body) { Routes[urlPart] = body; return this; }

        /// <summary>Make the next send fail like a dead connection (no HTTP response at all).</summary>
        public StubHandler Fail(Exception error)
        {
            _throws.Enqueue(error);
            return this;
        }

        protected override async Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var body = request.Content == null ? null : await request.Content.ReadAsStringAsync();
            Requests.Add((request.Method, request.RequestUri.AbsoluteUri, body));
            Authorizations.Add(request.Headers.Authorization == null
                ? null : request.Headers.Authorization.ToString());
            OnSend?.Invoke();
            if (_throws.Count > 0) throw _throws.Dequeue();
            foreach (var route in Routes)
                if (request.RequestUri.AbsoluteUri.Contains(route.Key))
                    return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(route.Value) };
            if (_responses.Count == 0)
                return new HttpResponseMessage(HttpStatusCode.NotFound) { Content = new StringContent("{}") };
            var (code, text) = _responses.Dequeue();
            return new HttpResponseMessage(code) { Content = new StringContent(text) };
        }
    }
}
