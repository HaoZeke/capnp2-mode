@0xc1d2e3f4a5b6c7d8;
# Navigation fixture: imports, nesting, methods.

using Types = import "types.capnp";
using Shared = import "/vendor/shared.capnp".Shared;

struct Outer {
  struct Inner {
    depth @0 :UInt8;
  }
  enum Kind {
    small @0;
    large @1;
  }
  inner @0 :Inner;
  kind @1 :Kind;
  where @2 :Types.Point;
  shape @3 :Types.Shape;
  shared @4 :Shared;
}

struct Second {
  first @0 :Outer;
  local @1 :Outer.Inner;
}

interface Svc {
  lookup @0 (key :Text) -> (value :Outer);
  store @1 (value :Second) -> ();
}

const defaultSecond :Second = ();

annotation note(struct) :Text;
