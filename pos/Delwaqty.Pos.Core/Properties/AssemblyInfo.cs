using System.Runtime.CompilerServices;

// The tests prove the hand-written PBKDF2 against the published vectors, and that needs the
// derivation itself rather than a round trip through it. Nothing else in the core is opened up.
[assembly: InternalsVisibleTo("Delwaqty.Pos.Core.Tests")]
