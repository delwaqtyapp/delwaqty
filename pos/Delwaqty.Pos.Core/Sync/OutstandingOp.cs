namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>An op still waiting to go, with the server's reason for the last attempt.</summary>
    public class OutstandingOp
    {
        public string OpId { get; set; }
        public string Type { get; set; }
        public string Reason { get; set; }
    }
}
