using System;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// "No answer" and "an answer" must never be the same branch. A refusal is final
    /// and the owner is told to correct something; no answer is the case a shop on a
    /// village connection works through by registering the shop on this PC.
    ///
    /// The expensive mistake is the other direction: calling a refusal "no answer"
    /// registers a shop locally that the server already refused, and that shop's sales
    /// queue for a claim that can never succeed.
    /// </summary>
    public sealed class TransportFailureTests
    {
        [Fact]
        public void An_rpc_refusal_is_an_answer_even_when_it_is_wrapped()
        {
            var refusal = new RpcException("cashier_create_shop", 400, "{\"message\":\"no\"}", "refused");
            Assert.False(TransportFailure.IsNoAnswer(refusal));
            Assert.False(TransportFailure.IsNoAnswer(new Exception("outer", refusal)));
        }

        [Fact]
        public void A_request_that_never_got_a_response_is_no_answer()
        {
            Assert.True(TransportFailure.IsNoAnswer(new HttpRequestException("no route to host")));
        }

        [Fact]
        public void A_timeout_is_no_answer()
        {
            Assert.True(TransportFailure.IsNoAnswer(new TaskCanceledException("The request was canceled due to the configured HttpClient.Timeout")));
        }

        [Fact]
        public void A_transport_failure_wrapped_by_a_caller_is_still_no_answer()
        {
            Assert.True(TransportFailure.IsNoAnswer(new InvalidOperationException("create failed",
                new HttpRequestException("connection refused"))));
        }

        [Fact]
        public void Anything_else_is_not_treated_as_no_answer()
        {
            Assert.False(TransportFailure.IsNoAnswer(new ArgumentException("bad name")));
            Assert.False(TransportFailure.IsNoAnswer(null));
        }
    }
}
