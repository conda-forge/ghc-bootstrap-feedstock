module THLib (mkProduct) where

import Language.Haskell.TH

-- Used from a splice in Main: forces ghc to load this module through its
-- in-process linker (and, transitively, base/template-haskell and libc).
mkProduct :: Integer -> Integer -> Q Exp
mkProduct a b = litE (integerL (a * b))
