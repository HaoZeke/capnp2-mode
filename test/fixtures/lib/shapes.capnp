@0xa3c218db420ad971;

struct Point {
  x @0 :Float64;
  y @1 :Float64;
}

enum Color {
  red @0;
  green @1;
}

struct Square {
  side @0 :Float64;
}

struct Shape {
  center @0 :Point;
  union {
    circle @1 :Float64;
    square @2 :Square;
  }
}
