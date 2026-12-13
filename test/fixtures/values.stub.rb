class Values
  #: (Rational) -> Rational
  def ratio(a0)
    0r
  end
  #: () -> Complex
  def complex
    0i
  end
  #: (IO) -> IO
  def io(a0)
    $stdout
  end
  #: () -> File
  def file
    File.new(__FILE__)
  end
  #: () -> Method
  def meth
    0.method(:to_s)
  end
end

class File
  #: () -> bool
  def tagged?
    true
  end
end
