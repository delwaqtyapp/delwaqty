using System;
using System.Net.Http;
using System.Net.Sockets;
using System.Threading.Tasks;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// "The server did not answer" and "the server said no" are different facts, and
    /// the till acts on the difference: a refusal is final and the shop owner is told
    /// to correct something, while no answer at all is the case a shop on a village
    /// connection is allowed to work through.
    ///
    /// The rule is one line and it is the whole point: an <see cref="RpcException"/>
    /// means an answer arrived - the status code and the body are on it - and anything
    /// transport-shaped with no <see cref="RpcException"/> anywhere in the chain means
    /// nothing came back. The walk goes through InnerException because a wrapped
    /// timeout is still a timeout, and the wrap is where a naive `catch (Exception)`
    /// loses the distinction.
    ///
    /// A false answer here is the expensive one: calling a refusal "no answer" would
    /// register a shop locally that the server has already refused, and that is a shop
    /// whose sales queue for a claim that can never succeed.
    /// </summary>
    public static class TransportFailure
    {
        public static bool IsNoAnswer(Exception ex)
        {
            for (var e = ex; e != null; e = e.InnerException)
            {
                // An answer, whatever it said. Nothing below it changes that.
                if (e is RpcException) return false;
                if (e is HttpRequestException) return true;
                if (e is TaskCanceledException) return true;   // HttpClient's timeout
                if (e is SocketException) return true;
            }
            return false;
        }
    }
}
