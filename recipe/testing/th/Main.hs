{-# LANGUAGE TemplateHaskell #-}
module Main (main) where

import Language.Haskell.TH (litE, stringL)
import THLib (mkProduct)

main :: IO ()
main = do
  putStrLn $(litE (stringL "th-ok"))
  print ($(mkProduct 6 7) :: Integer)
