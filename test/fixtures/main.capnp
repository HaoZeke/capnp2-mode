# Fixture for capnp2-mode navigation tests.
@0xd53b56504b96d86f;

using Cxx = import "/capnp/c++.capnp";
$Cxx.namespace("fixture");

using Shapes = import "lib/shapes.capnp";
using import "lib/shapes.capnp".Color;
using Pt = import "lib/shapes.capnp".Point;
using Sq = Shapes.Square;

const defaultName :Text = "main; {not a block}";

annotation label(struct, field) :Text;

struct Outer $label("outer") {
  id @0 :UInt64;

  struct Inner {
    value @0 :Int32;
    color @1 :Color;
  }

  enum Kind {
    plain @0;
    fancy @1;
  }

  inner @1 :Inner;
  kind @2 :Kind;

  union {
    none @3 :Void;
    point @4 :Pt;
  }

  info :group {
    name @5 :Text $label("n");
    detail :union {
      short @6 :Text;
      long @7 :Text;
    }
  }

  shape @8 :Shapes.Shape;
  square @9 :Sq;
}

interface Store {
  get @0 (id :UInt64) -> (value :Outer.Inner);
  put @1 (value :Outer) -> ();

  struct Options {
    verbose @0 :Bool;
  }
}

struct Holder {
  inner @0 :Outer.Inner;
  colors @1 :List(Color);
}
