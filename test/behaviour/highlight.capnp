@0xd1e2f3a4b5c6d7e8;
# Highlighting probe fixture for capnp2-behaviour-test.el.  Valid Cap'n Proto 1.4.0.

using Cxx = import "/capnp/c++.capnp";
$Cxx.namespace("probe::ns");

using Imported = import "types.capnp";
using ImportedPoint = Imported.Point;

annotation label(struct, field, enumerant, method) :Text;
annotation flag(*) :Void;

const answer :Int32 = 42;
const negative :Int32 = -17;
const hexValue :UInt32 = 0x1F;
const octalValue :UInt32 = 017;
const zero :UInt8 = 0;
const ratio :Float64 = 1.5;
const big :Float64 = 1e10;
const small :Float64 = 1.5e-3;
const trailing :Float64 = 1.;
const yes :Bool = true;
const no :Bool = false;
const forever :Float64 = inf;
const unknown :Float32 = nan;
const nothing :Void = void;
const blob :Data = 0x"de ad be ef";
const greeting :Text = "hello # not a comment";
const escaped :Text = "say \"hi\" # still a string";
const raw :Text = `backtick # string with "quotes" and it's fine
  ;
const embedded :Data = embed "highlight.capnp";
const point :ImportedPoint = (x = 1.0, y = -2.5);
const names :List(Text) = [
  "alpha",
  "beta"
];

struct Map(Key, Value) {
  entries @0 :List(Entry);
  struct Entry {
    key @0 :Key;
    value @1 :Value;
  }
}

struct Keywordish $label("kw") {
  # Fields named after contextual keywords are plain fields.
  on @0 :Text;
  from @1 :Text;
  in @2 :Text;
  as @3 :Text;
  of @4 :Text;
  with @5 :Text;
  fixed @6 :Text;
  structure @7 :Text;
  field2 @8 :Int32 = 2;
  interfaceName @9 :Text;
}

struct Everything $flag {
  id @0 :UInt64 $label("primary");
  name @1 :Text = "default";
  flags @2 :UInt32 = 0x0f;
  anyList @3 :AnyList;
  anyStruct @4 :AnyStruct;
  cap @5 :Capability;
  anyPtr @6 :AnyPointer;
  map @7 :Map(Text, Data);
  point @8 :ImportedPoint;
  color @9 :Color = green;
  kind :union {
    none @10 :Void;
    count @11 :Int64;
    detail :group {
      x @12 :Float32;
      y @13 :Float32;
    }
  }
  bytes @14 :Data;
  bool @15 :Bool;
  i8 @16 :Int8;
  u16 @17 :UInt16;
}

enum Color {
  red @0;
  green @1 $label("g");
  blue @2;
}

interface Base {
  ping @0 () -> ();
}

interface Service extends(Base) {
  get @0 (id :UInt64, verbose :Bool = false)
      -> (result :Everything);
  upload @1 (chunk :Data) -> stream;
  wrap @2 [T] (value :T) -> (box :Map(Text, T));
}
